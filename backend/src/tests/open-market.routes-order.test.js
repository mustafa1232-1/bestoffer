import assert from "node:assert/strict";
import test from "node:test";

import { openMarketRouter } from "../modules/open-market/open-market.routes.js";

function routeIndex(path, method = "get") {
  return openMarketRouter.stack.findIndex((layer) =>
    layer.route && layer.regexp?.test(path) && layer.route.methods?.[method] === true);
}

function middlewareIndex(name) {
  return openMarketRouter.stack.findIndex((layer) => !layer.route && layer.name === name);
}

test("open market public reads remain available to guests", () => {
  const authIndex = middlewareIndex("requireAuth");
  assert.notEqual(authIndex, -1);
  for (const path of ["/categories", "/listings", "/listings/42"]) {
    const index = routeIndex(path);
    assert.notEqual(index, -1, `GET ${path} must be registered`);
    assert.ok(index < authIndex, `GET ${path} must remain before requireAuth`);
  }
});

test("open market mutations remain authenticated", () => {
  const authIndex = middlewareIndex("requireAuth");
  for (const [path, method] of [["/listings", "post"], ["/listings/42/contact", "post"], ["/listings/42/status", "patch"]]) {
    const index = routeIndex(path, method);
    assert.notEqual(index, -1, `${method.toUpperCase()} ${path} must be registered`);
    assert.ok(index > authIndex, `${method.toUpperCase()} ${path} must remain authenticated`);
  }
});
