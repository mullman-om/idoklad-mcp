#!/usr/bin/env node
// HTTP entry point for running idoklad-mcp as a remote MCP server (e.g. on Google Cloud Run).
// Access control: the endpoint lives at /mcp/<MCP_PATH_SECRET>; every other path answers 404.
// Keep the secret long and random and store it only in the connector URL and the cloud secret store.
import { createServer as createHttpServer } from "node:http";
import { timingSafeEqual } from "node:crypto";
import { createMcpHandler } from "@modelcontextprotocol/server";
import { toNodeHandler } from "@modelcontextprotocol/node";
import { IdokladClient } from "./client.js";
import { ConfigError, loadConfig } from "./config.js";
import { createServer } from "./server.js";

function safeEqual(a: string, b: string): boolean {
  const x = Buffer.from(a);
  const y = Buffer.from(b);
  return x.length === y.length && timingSafeEqual(x, y);
}

try {
  const config = loadConfig();
  const secret = process.env.MCP_PATH_SECRET?.trim() ?? "";
  if (secret.length < 32) throw new ConfigError("MCP_PATH_SECRET must be set (at least 32 characters).");

  const client = new IdokladClient(config);
  const handler = createMcpHandler(() => createServer(client, config));
  const node = toNodeHandler(handler);
  const port = Number(process.env.PORT ?? 8080);

  createHttpServer((req, res) => {
    const path = (req.url ?? "/").split("?")[0];
    if (path === "/healthz") {
      res.writeHead(200, { "content-type": "text/plain" });
      res.end("ok");
      return;
    }
    const m = path.match(/^\/mcp\/([^/]+)\/?$/);
    if (!m || !safeEqual(m[1], secret)) {
      res.writeHead(404);
      res.end();
      return;
    }
    req.url = "/mcp" + (req.url!.includes("?") ? req.url!.slice(req.url!.indexOf("?")) : "");
    Promise.resolve(node(req, res)).catch((err) => {
      console.error("idoklad-mcp:", err);
      if (!res.headersSent) res.writeHead(500);
      res.end();
    });
  }).listen(port, () => {
    console.error(`idoklad-mcp http on :${port} (${config.readOnly ? "read-only" : "read-write"})`);
  });
} catch (err) {
  console.error(err instanceof ConfigError ? `idoklad-mcp: ${err.message}` : err);
  process.exit(1);
}
