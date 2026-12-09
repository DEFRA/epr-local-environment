#!/bin/sh
# The AWS resources the CDP uploader (github.com/DEFRA/cdp-uploader) needs, in Floci, as its own
# compose/01-start-localstack.sh makes them in LocalStack, plus the bucket waste-submit-reg-packaging-fe
# has it put packaging files in. Run by cdp-uploader-init; safe to run again.
set -eu

# Where a file waits to be scanned, and where a clean packaging file ends up
aws s3 mb s3://cdp-uploader-quarantine || true
aws s3 mb s3://waste-submit-packaging-files || true

# The scanner's results, and the uploader's callbacks to the consumer
aws sqs create-queue --queue-name cdp-clamav-results > /dev/null
aws sqs create-queue --queue-name cdp-uploader-scan-results-callback.fifo \
    --attributes '{"FifoQueue":"true","ContentBasedDeduplication":"true"}' > /dev/null
aws sqs create-queue --queue-name cdp-uploader-download-requests > /dev/null

# The uploader's upload sessions
if ! aws dynamodb describe-table --table-name cdp-uploader-session > /dev/null 2>&1; then
    aws dynamodb create-table --table-name cdp-uploader-session \
        --attribute-definitions AttributeName=id,AttributeType=S \
        --key-schema AttributeName=id,KeyType=HASH \
        --provisioned-throughput ReadCapacityUnits=1,WriteCapacityUnits=1 > /dev/null
    aws dynamodb update-time-to-live --table-name cdp-uploader-session \
        --time-to-live-specification Enabled=true,AttributeName=expiresAt > /dev/null
fi

# The mock virus scanner: told of every file that arrives in quarantine. It rejects any file
# whose name matches the uploader's MOCK_VIRUS_REGEX.
aws sqs create-queue --queue-name mock-clamav > /dev/null
aws s3api put-bucket-notification-configuration --bucket cdp-uploader-quarantine \
    --notification-configuration '{"QueueConfigurations":[{"QueueArn":"arn:aws:sqs:eu-west-2:000000000000:mock-clamav","Events":["s3:ObjectCreated:*"]}]}'

echo "Ready: CDP uploader buckets, queues and session table"
