#!/bin/sh
set -e

# Extract the DNS resolver from the container's /etc/resolv.conf.
# SPCS containers use an internal resolver that can reach Snowflake hosts.
export RESOLVER=$(awk '/^nameserver/{print $2; exit}' /etc/resolv.conf)
echo "Using DNS resolver: ${RESOLVER}"

# Substitute environment variables into the nginx config template.
# SNOWFLAKE_HOST and SNOWFLAKE_ACCOUNT are auto-set by SPCS.
# AGENT_DATABASE, AGENT_SCHEMA, AGENT_NAME are set in the service spec.
envsubst '${SNOWFLAKE_HOST} ${AGENT_DATABASE} ${AGENT_SCHEMA} ${AGENT_NAME} ${RESOLVER}' \
    < /etc/nginx/nginx.conf.template \
    > /etc/nginx/nginx.conf

echo "Starting agent-proxy for ${AGENT_DATABASE}.${AGENT_SCHEMA}.${AGENT_NAME}"
echo "Upstream: https://${SNOWFLAKE_HOST}/api/v2/databases/${AGENT_DATABASE}/schemas/${AGENT_SCHEMA}/agents/${AGENT_NAME}:run"

exec nginx -g 'daemon off;'
