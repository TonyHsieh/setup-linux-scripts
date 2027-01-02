// OpenCode plugin: shows a TUI toast revealing the actual LiteLLM backend model
// (Tier 1 Local GPU vs Tier 2 Monthly Subscription vs Tier 3 Cloud API) on every
// LiteLLM response by reading x-litellm-* HTTP response headers.

const PATCHED = Symbol.for("litellm-backend-toast.fetch-patched");

function describeRoute(headers) {
  const rawModel = headers.get("x-litellm-model-name") || "";
  const apiBase = headers.get("x-litellm-model-api-base") || "";
  const group = headers.get("x-litellm-model-group") || "";
  const providerServer = headers.get("llm_provider-server") || "";
  const fallbacks = Number(headers.get("x-litellm-attempted-fallbacks") || "0");
  const model = rawModel.replace(/^openai\//, "");

  if (apiBase.includes("asus-gpu") || providerServer.toLowerCase().includes("llama")) {
    return {
      title: "LiteLLM · Tier 1 (Local GPU)",
      message: `${model || "qwen4-local"} (${providerServer || "asus-gpu"})`,
      variant: "success",
    };
  }

  if (apiBase.includes(":8787") || model.startsWith("sub-") || model === "subscription-default") {
    const fbNote = fallbacks > 0 ? ` · fallback #${fallbacks}` : "";
    return {
      title: "LiteLLM · Tier 2 (Monthly Sub)",
      message: `${model === "subscription-default" ? "cli-sub-bridge (agy)" : model}${fbNote}`,
      variant: "info",
    };
  }

  const fbNote = fallbacks > 0 ? ` · fallback #${fallbacks} from ${group || "tier-local"}` : "";
  return {
    title: "LiteLLM · Tier 3 (Cloud API)",
    message: `${model || rawModel}${fbNote}`,
    variant: fallbacks > 0 ? "warning" : "info",
  };
}

let activeClient = null;
let lastToastKey = "";
let lastToastAt = 0;

function ensureFetchHook() {
  if (typeof globalThis.fetch !== "function" || globalThis.fetch[PATCHED]) {
    return;
  }
  const origFetch = globalThis.fetch;
  const wrappedFetch = async function (...args) {
    const res = await origFetch.apply(this, args);
    try {
      const modelName = res?.headers?.get?.("x-litellm-model-name");
      if (modelName && activeClient?.tui?.showToast) {
        const info = describeRoute(res.headers);
        const now = Date.now();
        const key = `${info.title}|${info.message}`;
        // Deduplicate rapid multi-call bursts (e.g. parallel tool/title calls within 2s)
        if (key !== lastToastKey || now - lastToastAt > 2000) {
          lastToastKey = key;
          lastToastAt = now;
          activeClient.tui
            .showToast({
              body: {
                title: info.title,
                message: info.message,
                variant: info.variant,
                duration: 4500,
              },
            })
            .catch(() => {});
        }
      }
    } catch {
      // Never interfere with provider responses
    }
    return res;
  };
  wrappedFetch[PATCHED] = true;
  globalThis.fetch = wrappedFetch;
}

const LiteLLMBackendToastPlugin = async ({ client }) => {
  activeClient = client;
  ensureFetchHook();
  return {};
};

export default {
  id: "local.litellm-backend-toast",
  server: LiteLLMBackendToastPlugin,
  setup() {},
};
