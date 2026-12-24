# Nexus simulator — WXCC and Webex connector mock (Revup)

Point Revup at the cluster simulator API instead of the embedded duplicate services.

| Variable | Example | Purpose |
|----------|---------|---------|
| `NEXUS_SIMULATOR_UI_URL` | `https://simulator.yourbrain.tech` | Enterprise simulator UI (WXCC admin at `/simulators/wxcc`) |
| `WXCC_SIMULATOR_BASE_URL` | `https://simulator.yourbrain.tech/api/v1/simulator` | WXCC REST for Revup UI + call scripts |
| `WEBEX_CONNECTOR_MOCK_URL` | `https://simulator.yourbrain.tech/api/v1/webex` | Optional; overrides auto-derived mock URL from WXCC base |

Revup `GET /api/v1/config/simulator` exposes `wxccApiUrl` and `webexMockApiUrl` for the frontend.

Optional nginx proxy: route Revup `/api/v1/webex` to the simulator mock when `WEBEX_CONNECTOR_MOCK_URL` is set internally.