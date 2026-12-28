// The host half of Mana's network runtime, as @mana-app/types carries it
// (MIT, Copyright (c) 2022 Shedrach Uzoukwu): scopes, retries, cookies, limits.
// GENERATED from @mana-app/types/src/runtime/http. Do not edit.
"use strict";

(() => {
  var __async = (__this, __arguments, generator) => {
    return new Promise((resolve, reject) => {
      var fulfilled = (value) => {
        try {
          step(generator.next(value));
        } catch (e) {
          reject(e);
        }
      };

      var rejected = (value) => {
        try {
          step(generator.throw(value));
        } catch (e) {
          reject(e);
        }
      };

      var step = (x) =>
        x.done
          ? resolve(x.value)
          : Promise.resolve(x.value).then(fulfilled, rejected);
      step((generator = generator.apply(__this, __arguments)).next());
    });
  };

  // src/runtime/http/abort.ts
  function installAbortController() {
    const host = globalThis;

    if (host.AbortController) {
      return;
    }

    class Signal {
      constructor() {
        this.aborted = false;
        this.onabort = null;
        this.listeners = /* @__PURE__ */ new Set();
      }

      addEventListener(type, listener) {
        if (type === "abort" && listener) {
          this.listeners.add(listener);
        }
      }

      removeEventListener(type, listener) {
        if (type === "abort") {
          this.listeners.delete(listener);
        }
      }

      throwIfAborted() {
        if (this.aborted) {
          throw this.reason;
        }
      }

      abort(reason) {
        if (this.aborted) {
          return;
        }

        this.aborted = true;
        this.reason = reason;
        const event = { type: "abort", target: this };

        for (const listener of this.listeners) {
          try {
            listener(event);
          } catch (error) {
            setTimeout(() => {
              throw error;
            }, 0);
          }
        }

        this.listeners.clear();
        this.onabort?.(event);
      }

      static abort(reason) {
        const value = new Signal();
        value.abort(reason ?? new Error("Aborted"));

        return value;
      }

      static timeout(ms) {
        const value = new Signal();
        setTimeout(() => value.abort(new Error("Timeout")), ms);

        return value;
      }
    }

    host.AbortSignal = Signal;
    host.AbortController = class {
      constructor() {
        this.signal = new Signal();
      }

      abort(reason) {
        this.signal.abort(reason ?? new Error("Aborted"));
      }
    };
  }

  // src/runtime/http/types.ts
  var BridgeOperation = /* @__PURE__ */ ((BridgeOperation2) => {
    BridgeOperation2[(BridgeOperation2["Fetch"] = 0)] = "Fetch";
    BridgeOperation2[(BridgeOperation2["Read"] = 1)] = "Read";
    BridgeOperation2[(BridgeOperation2["Release"] = 2)] = "Release";
    BridgeOperation2[(BridgeOperation2["Cancel"] = 3)] = "Cancel";
    BridgeOperation2[(BridgeOperation2["CreateBody"] = 4)] = "CreateBody";
    BridgeOperation2[(BridgeOperation2["RetainBody"] = 5)] = "RetainBody";
    BridgeOperation2[(BridgeOperation2["Invalidate"] = 6)] = "Invalidate";
    BridgeOperation2[(BridgeOperation2["BeginOperation"] = 7)] =
      "BeginOperation";
    BridgeOperation2[(BridgeOperation2["EndOperation"] = 8)] = "EndOperation";
    BridgeOperation2[(BridgeOperation2["Decrypt"] = 9)] = "Decrypt";
    BridgeOperation2[(BridgeOperation2["DeriveKey"] = 10)] = "DeriveKey";

    return BridgeOperation2;
  })(BridgeOperation || {});

  var imageDispatch = /* @__PURE__ */ Symbol.for("mana.http.image.v1");
  var responseExport = /* @__PURE__ */ Symbol.for("mana.http.response.v1");

  // src/runtime/http/image.ts
  function loadImage(source, request) {
    return __async(this, null, function* () {
      const method =
        request.origin === 1 /* Cover */
          ? "getCoverTransport"
          : request.origin === 2 /* Page */
            ? "getPageTransport"
            : void 0;

      if (!method) {
        throw new TypeError("Invalid image request origin");
      }

      const client = source[method]?.(request);

      if (!client || typeof client[imageDispatch] !== "function") {
        throw new TypeError(`${method} must return an HttpClient`);
      }

      const response = yield client[imageDispatch](request);

      try {
        response.requireOk();

        return yield response[responseExport]();
      } finally {
        response.releaseNative();
      }
    });
  }

  // src/runtime/http/operation.ts
  var key = /* @__PURE__ */ Symbol.for("mana.http.operations.v1");

  function state() {
    const host = globalThis;

    return (
      host[key] ??
      (host[key] = {
        operations: /* @__PURE__ */ new Map(),
        cancelled: /* @__PURE__ */ new Set(),
        sequence: 0,
        installed: false,
      })
    );
  }

  function cancelled() {
    const error = new Error("Source operation finished or was cancelled");
    error.name = "AbortError";

    return error;
  }

  function within(operation, callback) {
    const storage = state();
    const previous = storage.current;
    storage.current = operation;

    try {
      return callback();
    } finally {
      storage.current = previous;
    }
  }

  var HttpOperation = class {
    constructor(id) {
      this.id = id;
      this.controller = new AbortController();
      this.bodies = /* @__PURE__ */ new Set();
      this.exported = /* @__PURE__ */ new Set();
      this.closed = false;
    }

    check() {
      if (this.closed || this.controller.signal.aborted) {
        throw cancelled();
      }
    }

    open(host) {
      this.check();

      if (!this.ready) {
        this.host = host;
        this.ready = host.send({
          operation: 7 /* BeginOperation */,
          operationID: this.id,
        });
        void this.ready.catch(() => {});
      }

      return this.ready;
    }

    own(body) {
      this.check();
      this.bodies.add(body);
    }

    exportBody(bodyID) {
      this.check();
      this.exported.add(bodyID);
    }

    close(succeeded) {
      return __async(this, null, function* () {
        if (this.closed) {
          return;
        }

        this.closed = true;
        this.controller.abort();

        for (const body of this.bodies) {
          body.expire();
        }

        this.bodies.clear();

        try {
          if (this.ready) {
            yield this.ready;
            yield this.host.send({
              operation: 8 /* EndOperation */,
              operationID: this.id,
              keepBodyIDs: succeeded ? [...this.exported] : [],
            });
          }
        } catch (error) {
          if (!this.host?.signal?.aborted) {
            throw error;
          }
        } finally {
          this.exported.clear();
        }
      });
    }
  };

  function installHttpOperationScope() {
    const storage = state();

    if (storage.installed) {
      return;
    }

    storage.installed = true;
    const originalThen = Promise.prototype.then;

    Promise.prototype.then = function (fulfilled, rejected) {
      const operation = storage.current;
      const bind = (callback) =>
        typeof callback === "function"
          ? function (...args) {
              return within(operation, () => callback.apply(this, args));
            }
          : callback;

      return originalThen.call(this, bind(fulfilled), bind(rejected));
    };

    const root = globalThis;

    for (const name of ["setTimeout", "setInterval", "queueMicrotask"]) {
      const schedule = root[name];

      if (typeof schedule !== "function") {
        continue;
      }

      root[name] = function (callback, ...args) {
        const operation = storage.current;
        const bound =
          typeof callback === "function"
            ? (...values) => within(operation, () => callback(...values))
            : callback;

        return schedule.call(root, bound, ...args);
      };
    }
  }

  function runHttpOperation(callback, id) {
    return __async(this, null, function* () {
      installHttpOperationScope();
      const storage = state();
      const operationID = id ?? `http-operation-${++storage.sequence}`;

      if (storage.operations.has(operationID)) {
        throw new Error("Duplicate source operation");
      }

      const operation = new HttpOperation(operationID);
      storage.operations.set(operationID, operation);

      if (storage.cancelled.delete(operationID)) {
        operation.controller.abort();
      }

      let succeeded = false;
      let onAbort;

      try {
        operation.check();
        const stopped = new Promise((_, reject) => {
          onAbort = () => reject(cancelled());
          operation.controller.signal.addEventListener("abort", onAbort, {
            once: true,
          });
        });
        const result = yield Promise.race([
          within(operation, () =>
            Promise.resolve().then(() => {
              operation.check();

              return callback();
            }),
          ),
          stopped,
        ]);
        succeeded = true;

        return result;
      } finally {
        if (onAbort) {
          operation.controller.signal.removeEventListener("abort", onAbort);
        }

        try {
          yield operation.close(succeeded);
        } catch (error) {
          if (succeeded) {
            throw error;
          }
        } finally {
          storage.operations.delete(operationID);
        }
      }
    });
  }

  function cancelHttpOperation(id) {
    const storage = state();
    const operation = storage.operations.get(id);

    if (operation) {
      operation.controller.abort();
    } else {
      storage.cancelled.add(id);

      if (storage.cancelled.size > 256) {
        storage.cancelled.delete(storage.cancelled.values().next().value);
      }
    }
  }

  function cancelAllHttpOperations() {
    for (const operation of state().operations.values()) {
      operation.controller.abort();
    }

    state().cancelled.clear();
  }

  // http-host.ts
  globalThis.ManaHTTP = {
    BridgeOperation,
    installHttpOperationScope,
    runHttpOperation,
    cancelHttpOperation,
    cancelAllHttpOperations,
    loadImage,
  };
  installAbortController();
})();
