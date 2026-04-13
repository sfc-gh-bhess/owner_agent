-- =============================================================================
-- Deploy the Cortex Agent Proxy to SPCS
-- =============================================================================
-- Replace all <YOUR_*> placeholders before running.

-- 1. Create the service
CREATE SERVICE <YOUR_DB>.<YOUR_SCHEMA>.<YOUR_SERVICE_NAME>
  IN COMPUTE POOL <YOUR_COMPUTE_POOL>
  FROM SPECIFICATION $$
spec:
  containers:
  - name: agent-proxy
    image: /<YOUR_DB>/<YOUR_SCHEMA>/<YOUR_REPO>/agent-proxy:latest
    env:
      AGENT_DATABASE: "<YOUR_AGENT_DATABASE>"
      AGENT_SCHEMA: "<YOUR_AGENT_SCHEMA>"
      AGENT_NAME: "<YOUR_AGENT_NAME>"
    resources:
      requests:
        memory: 256Mi
        cpu: 500m
      limits:
        memory: 512Mi
        cpu: 1000m
    readinessProbe:
      port: 8080
      path: /health
  endpoints:
  - name: proxy
    port: 8080
    public: true
$$
  MIN_INSTANCES = 1
  MAX_INSTANCES = 1;

-- 2. Check service status
SELECT SYSTEM$GET_SERVICE_STATUS('<YOUR_DB>.<YOUR_SCHEMA>.<YOUR_SERVICE_NAME>');

-- 3. Get the public endpoint URL
SHOW ENDPOINTS IN SERVICE <YOUR_DB>.<YOUR_SCHEMA>.<YOUR_SERVICE_NAME>;

-- 4. Grant access to a consumer role (optional)
-- GRANT USAGE ON DATABASE <YOUR_DB> TO ROLE <CONSUMER_ROLE>;
-- GRANT USAGE ON SCHEMA <YOUR_DB>.<YOUR_SCHEMA> TO ROLE <CONSUMER_ROLE>;
-- GRANT SERVICE ROLE <YOUR_DB>.<YOUR_SCHEMA>.<YOUR_SERVICE_NAME>!ALL_ENDPOINTS_USAGE TO ROLE <CONSUMER_ROLE>;

-- =============================================================================
-- Usage: POST to the endpoint URL with a standard agent:run request body.
--
-- Example (streaming):
--   curl -X POST "https://<ENDPOINT_URL>/" \
--     -H "Authorization: Snowflake Token=\"<YOUR_PAT_TOKEN>\"" \
--     -H "Content-Type: application/json" \
--     -H "Accept: text/event-stream" \
--     -d '{"messages":[{"role":"user","content":[{"type":"text","text":"Hello"}]}]}'
--
-- Example (non-streaming):
--   curl -X POST "https://<ENDPOINT_URL>/" \
--     -H "Authorization: Snowflake Token=\"<YOUR_PAT_TOKEN>\"" \
--     -H "Content-Type: application/json" \
--     -H "Accept: application/json" \
--     -d '{"messages":[{"role":"user","content":[{"type":"text","text":"Hello"}]}],"stream":false}'
-- =============================================================================
