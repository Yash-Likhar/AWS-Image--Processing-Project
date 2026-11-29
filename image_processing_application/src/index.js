
import {
    S3Client,
    GetObjectCommand,
    PutObjectCommand,
    CopyObjectCommand
} from "@aws-sdk/client-s3";

import {
    SNSClient,
    PublishCommand
} from "@aws-sdk/client-sns";

import sharp from "sharp";

const s3 = new S3Client({});
const sns = new SNSClient({});

const ORIGINAL_BUCKET = process.env.ORIGINAL_BUCKET;
const PROCESSED_BUCKET = process.env.PROCESSED_BUCKET;
const SNS_TOPIC_ARN = process.env.SNS_TOPIC_ARN;

const MAX_FILE_SIZE = 10 * 1024 * 1024;
const MAX_PIXELS = 40_000_000;

const ALLOWED_FORMATS = ["jpeg", "png", "webp", "heif"];

class PermanentImageError extends Error {
    constructor(message, contentType = null) {
        super(message);
        this.name = "PermanentImageError";
        this.contentType = contentType;
    }
}

function decodeS3Key(encodedKey) {
    return decodeURIComponent(encodedKey.replace(/\+/g, " "));
}

function getOutputKey(key) {
    return key.replace(/\.[^/.]+$/, ".jpg");
}

function getCopySource(bucket, key) {
    const encodedKey = key
        .split("/")
        .map(encodeURIComponent)
        .join("/");

    return `${bucket}/${encodedKey}`;
}

async function rejectImage(bucket, key, contentType, reason) {
    await s3.send(
        new CopyObjectCommand({
            Bucket: PROCESSED_BUCKET,
            Key: `rejected/${key}`,
            CopySource: getCopySource(bucket, key),
            MetadataDirective: "REPLACE",
            ContentType: contentType || "application/octet-stream",
            Metadata: {
                rejectionreason: reason.slice(0, 500)
            }
        })
    );

    console.warn(`Rejected image: s3://${bucket}/${key}`);
    console.warn(`Reason: ${reason}`);
}

async function sendRejectionNotification(bucket, key, reason) {
    await sns.send(
        new PublishCommand({
            TopicArn: SNS_TOPIC_ARN,
            Subject: "Image Rejected - Image Processing Project",
            Message: [
                "An uploaded file was rejected.",
                "",
                `Bucket: ${bucket}`,
                `Object: ${key}`,
                `Reason: ${reason}`
            ].join("\n")
        })
    );

    console.log(`SNS rejection notification sent for: ${key}`);
}

async function processImage(bucket, key) {
    const response = await s3.send(
        new GetObjectCommand({
            Bucket: bucket,
            Key: key
        })
    );

    const contentType = response.ContentType;

    if (
        response.ContentLength == null ||
        response.ContentLength > MAX_FILE_SIZE
    ) {
        throw new PermanentImageError(
            `File size exceeds the ${MAX_FILE_SIZE / 1024 / 1024} MB limit or is unknown`,
            contentType
        );
    }

    const inputBuffer = Buffer.from(
        await response.Body.transformToByteArray()
    );

    let metadata;

    try {
        metadata = await sharp(inputBuffer, {
            limitInputPixels: MAX_PIXELS
        }).metadata();
    } catch (error) {
        throw new PermanentImageError(
            `Invalid or corrupted image: ${error.message}`,
            contentType
        );
    }

    if (!ALLOWED_FORMATS.includes(metadata.format)) {
        throw new PermanentImageError(
            `Unsupported image format: ${metadata.format || "unknown"}`,
            contentType
        );
    }

    if (!metadata.width || !metadata.height) {
        throw new PermanentImageError(
            "Image dimensions are missing or invalid",
            contentType
        );
    }

    if (metadata.width * metadata.height > MAX_PIXELS) {
        throw new PermanentImageError(
            `Image exceeds the ${MAX_PIXELS} pixel limit`,
            contentType
        );
    }

    const outputKey = getOutputKey(key);

    let optimizedBuffer;
    let thumbnailBuffer;

    try {
        optimizedBuffer = await sharp(inputBuffer, {
            limitInputPixels: MAX_PIXELS
        })
            .rotate()
            .resize(1920, 1920, {
                fit: "inside",
                withoutEnlargement: true
            })
            .jpeg({
                quality: 80,
                mozjpeg: true
            })
            .toBuffer();

        thumbnailBuffer = await sharp(inputBuffer, {
            limitInputPixels: MAX_PIXELS
        })
            .rotate()
            .resize(300, 300, {
                fit: "inside",
                withoutEnlargement: true
            })
            .jpeg({
                quality: 75
            })
            .toBuffer();

    } catch (error) {
        throw new PermanentImageError(
            `Image processing failed: ${error.message}`,
            contentType
        );
    }

    await s3.send(
        new PutObjectCommand({
            Bucket: PROCESSED_BUCKET,
            Key: `optimized/${outputKey}`,
            Body: optimizedBuffer,
            ContentType: "image/jpeg"
        })
    );

    await s3.send(
        new PutObjectCommand({
            Bucket: PROCESSED_BUCKET,
            Key: `thumbnails/${outputKey}`,
            Body: thumbnailBuffer,
            ContentType: "image/jpeg"
        })
    );

    console.log(`Successfully processed: ${key}`);
}

export const handler = async (event) => {
    const batchItemFailures = [];

    for (const message of event.Records || []) {
        try {
            const s3Event = JSON.parse(message.body);

            for (const record of s3Event.Records || []) {
                const bucket = record.s3.bucket.name;
                const key = decodeS3Key(record.s3.object.key);

                try {
                    if (bucket !== ORIGINAL_BUCKET) {
                        throw new PermanentImageError(
                            `Unexpected source bucket: ${bucket}`
                        );
                    }

                    await processImage(bucket, key);

                } catch (error) {
                    if (error instanceof PermanentImageError) {
                        await rejectImage(
                            bucket,
                            key,
                            error.contentType,
                            error.message
                        );

                        await sendRejectionNotification(
                            bucket,
                            key,
                            error.message
                        );

                    } else {
                        throw error;
                    }
                }
            }

        } catch (error) {
            console.error(
                `SQS message failed: ${message.messageId}`,
                error
            );

            batchItemFailures.push({
                itemIdentifier: message.messageId
            });
        }
    }

    return {
        batchItemFailures
    };
};
