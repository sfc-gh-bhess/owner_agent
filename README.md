# Cortex Agent Proxy for SPCS 

An nginx-based reverse proxy that runs as a Snowpark Container Services (SPCS) service. It forwards requests to the Cortex Agents `:run` API using the **service owner's credentials** instead of the caller's, effectively granting owner's-rights access to a specific Cortex Agent.

## How it works

1. A caller sends a `POST /` request to the SPCS public endpoint with a standard agent `:run` request body.
2. nginx reads the SPCS-managed OAuth token from `/snowflake/session/token` on every request (via the NJS module), so the token is never stale.
3. nginx forwards the request to `https://<SNOWFLAKE_HOST>/api/v2/databases/<DB>/schemas/<SCHEMA>/agents/<NAME>:run` with the service token in the `Authorization` header.
4. The Cortex Agent executes under the **service owner's role**, not the caller's.
5. Both streaming (SSE) and non-streaming JSON responses pass through transparently.

## Prerequisites

- **Docker** installed locally (for building the image)
- **Snowflake CLI** (`snow`) installed and configured with a connection
- A **Cortex Agent** already created in your Snowflake account
- A **compute pool** in your account (or permission to create one)
- An **image repository** in your account (or permission to create one)
- The role you use to create the service must have:
  - `USAGE` on the agent's database and schema
  - `USAGE` on the agent itself
  - `BIND SERVICE ENDPOINT` privilege on the account (required for public endpoints)

## Step 1: Create SPCS prerequisites (if needed)

If you don't already have a compute pool and image repository, create them:

```sql
-- Create a compute pool (adjust size as needed)
CREATE COMPUTE POOL IF NOT EXISTS my_compute_pool
  MIN_NODES = 1
  MAX_NODES = 1
  INSTANCE_FAMILY = CPU_X64_XS;

-- Create an image repository
CREATE IMAGE REPOSITORY IF NOT EXISTS my_db.my_schema.my_repo;
```

Verify they exist:

```sql
SHOW COMPUTE POOLS;
SHOW IMAGE REPOSITORIES;
```

Note the **repository URL** from the output. It looks like:
```
<orgname>-<acctname>.registry.snowflakecomputing.com/my_db/my_schema/my_repo
```

## Step 2: Build and push the Docker image

Log in to the Snowflake image registry:

```bash
snow spcs image-registry login --connection <your_connection>
```

Build, tag, and push the image:

```bash
# Build for linux/amd64 (required by SPCS)
docker build --platform linux/amd64 -t agent-proxy:latest .

# Tag for your Snowflake registry
docker tag agent-proxy:latest \
  <orgname>-<acctname>.registry.snowflakecomputing.com/my_db/my_schema/my_repo/agent-proxy:latest

# Push
docker push \
  <orgname>-<acctname>.registry.snowflakecomputing.com/my_db/my_schema/my_repo/agent-proxy:latest
```

Replace `<orgname>-<acctname>.registry.snowflakecomputing.com/my_db/my_schema/my_repo` with your actual repository URL from Step 1.

## Step 3: Deploy the service

Edit `deploy.sql` and replace all `<YOUR_*>` placeholders:

| Placeholder | Description | Example |
|---|---|---|
| `<YOUR_DB>` | Database where the SPCS service lives | `MY_DB` |
| `<YOUR_SCHEMA>` | Schema where the SPCS service lives | `MY_SCHEMA` |
| `<YOUR_SERVICE_NAME>` | Name for the SPCS service | `AGENT_PROXY` |
| `<YOUR_COMPUTE_POOL>` | Compute pool name | `MY_COMPUTE_POOL` |
| `<YOUR_REPO>` | Image repository name | `MY_REPO` |
| `<YOUR_AGENT_DATABASE>` | Database containing the Cortex Agent | `AGENTS_DB` |
| `<YOUR_AGENT_SCHEMA>` | Schema containing the Cortex Agent | `AGENTS_SCHEMA` |
| `<YOUR_AGENT_NAME>` | Name of the Cortex Agent | `MY_AGENT` |

Then run the first three statements in `deploy.sql`:

```sql
-- Create the service (statement 1 from deploy.sql)
CREATE SERVICE MY_DB.MY_SCHEMA.AGENT_PROXY
  IN COMPUTE POOL MY_COMPUTE_POOL
  FROM SPECIFICATION $$
spec:
  containers:
  - name: agent-proxy
    image: /MY_DB/MY_SCHEMA/MY_REPO/agent-proxy:latest
    env:
      AGENT_DATABASE: "AGENTS_DB"
      AGENT_SCHEMA: "AGENTS_SCHEMA"
      AGENT_NAME: "MY_AGENT"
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
```

Wait for the service to be ready:

```sql
-- Poll until status shows "READY"
SELECT SYSTEM$GET_SERVICE_STATUS('MY_DB.MY_SCHEMA.AGENT_PROXY');
```

Get the public endpoint URL:

```sql
SHOW ENDPOINTS IN SERVICE MY_DB.MY_SCHEMA.AGENT_PROXY;
```

The `ingress_url` column contains the URL you'll use to call the proxy.

## Step 4: Grant access to consumer roles (optional)

If other roles need to call the proxy endpoint, grant them access:

```sql
GRANT USAGE ON DATABASE MY_DB TO ROLE <CONSUMER_ROLE>;
GRANT USAGE ON SCHEMA MY_DB.MY_SCHEMA TO ROLE <CONSUMER_ROLE>;
GRANT SERVICE ROLE MY_DB.MY_SCHEMA.AGENT_PROXY!ALL_ENDPOINTS_USAGE TO ROLE <CONSUMER_ROLE>;
```

## Usage

### Streaming request (default)

```bash
curl -X POST "https://<ENDPOINT_URL>/" \
  -H "Authorization: Snowflake Token=\"<YOUR_PAT_TOKEN>\"" \
  -H "Content-Type: application/json" \
  -H "Accept: text/event-stream" \
  -d '{
    "messages": [
      {
        "role": "user",
        "content": [{"type": "text", "text": "What is the total revenue for 2024?"}]
      }
    ]
  }'
```

### Non-streaming request

```bash
curl -X POST "https://<ENDPOINT_URL>/" \
  -H "Authorization: Snowflake Token=\"<YOUR_PAT_TOKEN>\"" \
  -H "Content-Type: application/json" \
  -H "Accept: application/json" \
  -d '{
    "messages": [
      {
        "role": "user",
        "content": [{"type": "text", "text": "What is the total revenue for 2024?"}]
      }
    ],
    "stream": false
  }'
```

### With threads (multi-turn conversation)

```bash
curl -X POST "https://<ENDPOINT_URL>/" \
  -H "Authorization: Snowflake Token=\"<YOUR_PAT_TOKEN>\"" \
  -H "Content-Type: application/json" \
  -d '{
    "thread_id": 12345,
    "parent_message_id": 67890,
    "messages": [
      {
        "role": "user",
        "content": [{"type": "text", "text": "Can you break that down by region?"}]
      }
    ]
  }'
```

The `<YOUR_PAT_TOKEN>` is the caller's programmatic access token (PAT) used to authenticate to the SPCS public endpoint. The proxy replaces this with the service owner's OAuth token before forwarding to the Cortex Agents API.

### Supported request body fields

The proxy forwards the entire request body as-is. All fields supported by the Cortex Agents `:run` API work, including:

- `messages` -- conversation messages
- `stream` -- `true` (default) for SSE, `false` for JSON
- `thread_id` / `parent_message_id` -- for multi-turn conversations
- `tool_choice` -- tool selection configuration

## Deploying for a different agent

The same Docker image works for any Cortex Agent. To proxy a different agent, deploy a new service with different environment variables:

```sql
CREATE SERVICE MY_DB.MY_SCHEMA.ANOTHER_AGENT_PROXY
  IN COMPUTE POOL MY_COMPUTE_POOL
  FROM SPECIFICATION $$
spec:
  containers:
  - name: agent-proxy
    image: /MY_DB/MY_SCHEMA/MY_REPO/agent-proxy:latest
    env:
      AGENT_DATABASE: "OTHER_DB"
      AGENT_SCHEMA: "OTHER_SCHEMA"
      AGENT_NAME: "OTHER_AGENT"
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
```

No image rebuild needed.

## Updating the service

If you rebuild the image (e.g., after code changes), push the new image and then update the service in place. Do not drop and recreate the service, as that changes the endpoint URL.

```bash
docker build --platform linux/amd64 -t agent-proxy:latest .
docker tag agent-proxy:latest <REGISTRY_URL>/agent-proxy:latest
docker push <REGISTRY_URL>/agent-proxy:latest
```

```sql
ALTER SERVICE MY_DB.MY_SCHEMA.AGENT_PROXY FROM SPECIFICATION $$
-- paste the full spec YAML here
$$;
```

## Troubleshooting

### Check service status

```sql
SELECT SYSTEM$GET_SERVICE_STATUS('MY_DB.MY_SCHEMA.AGENT_PROXY');
```

### View container logs

```sql
SELECT SYSTEM$GET_SERVICE_LOGS('MY_DB.MY_SCHEMA.AGENT_PROXY', 0, 'agent-proxy');
```

### Common issues

| Symptom | Likely cause | Fix |
|---|---|---|
| Service stuck in `PENDING` | Compute pool not ready or image not found | Check `SHOW COMPUTE POOLS` and verify the image path matches exactly (case-sensitive, leading slash required) |
| `502 Bad Gateway` | Snowflake host DNS resolution failed | Check container logs; the resolver in nginx.conf uses 8.8.8.8 -- this should work in SPCS |
| `403 Forbidden` | Service owner role lacks access to the agent | Grant `USAGE` on the agent's database, schema, and the agent itself to the service owner role |
| `405 Not Allowed` | Client sent a non-POST request | Only `POST /` is supported |
| Streaming responses arrive all at once | Intermediate proxy buffering | This shouldn't happen with the SPCS proxy, but verify `proxy_buffering off` is set in the nginx config |

## Architecture

```
Client (PAT auth)
    |
    | POST / {messages: [...], stream: true/false}
    v
SPCS Public Endpoint (Snowflake OAuth)
    |
    v
nginx (agent-proxy container)
    |  - Reads /snowflake/session/token on every request (NJS)
    |  - Sets Authorization: Bearer <service_token>
    |  - Forwards request body as-is
    v
Snowflake Cortex Agents :run API
    (executes as service owner role)
```
