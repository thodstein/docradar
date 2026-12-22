/**
 * Offline-config web search provider for OpenCode (V2 plugin).
 *
 * OpenCode Web Search / API-key providers are unavailable in this workspace
 * (hosted search returns 403 for Go workspaces, and no EXA/TAVILY/... keys are
 * configured). This plugin registers a built-in `websearch` provider backed by
 * Bing's public HTML results page, so the standard `websearch` tool works
 * without extra credentials.
 *
 * Provider ID: `docradar-bing` (global copy uses `local-bing` to avoid ID
 * collisions when both are loaded).
 */
import { Plugin } from "@opencode/plugin"

const PROVIDER_ID = "docradar-bing"

interface SearchResult {
  url: string
  title: string
  content: string
  time: Record<string, unknown>
}

function decodeHtmlEntities(input: string): string {
  return input
    .replace(/&nbsp;/gi, " ")
    .replace(/&amp;/gi, "&")
    .replace(/&quot;/gi, '"')
    .replace(/&#0?39;|&apos;/gi, "'")
    .replace(/&lt;/gi, "<")
    .replace(/&gt;/gi, ">")
    .replace(/&#x([0-9a-f]+);/gi, (_m, hex: string) => {
      try {
        return String.fromCodePoint(parseInt(hex, 16))
      } catch {
        return ""
      }
    })
    .replace(/&#(\d+);/g, (_m, dec: string) => {
      try {
        return String.fromCodePoint(parseInt(dec, 10))
      } catch {
        return ""
      }
    })
}

function stripHtml(input: string): string {
  return decodeHtmlEntities(
    input
      .replace(/<script[\s\S]*?<\/script>/gi, " ")
      .replace(/<style[\s\S]*?<\/style>/gi, " ")
      .replace(/<[^>]+>/g, " "),
  )
    .replace(/\s+/g, " ")
    .trim()
}

function decodeBingUrl(href: string): string {
  const raw = decodeHtmlEntities(href)
  try {
    const parsed = new URL(raw, "https://www.bing.com")
    const wrapped = parsed.searchParams.get("u")
    if (parsed.pathname.startsWith("/ck/") && wrapped && wrapped.startsWith("a1")) {
      const decoded = Buffer.from(wrapped.slice(2), "base64url").toString("utf8")
      if (/^https?:\/\//i.test(decoded)) return decoded
    }
  } catch {
    // fall through to raw URL
  }
  return raw
}

function parseBingResults(html: string, limit: number): SearchResult[] {
  const out: SearchResult[] = []
  const blocks = html.split(/<li class="b_algo"/i).slice(1)
  for (const block of blocks) {
    const anchor = block.match(/<h2[^>]*>\s*<a\b[^>]*href="([^"]+)"[^>]*>([\s\S]*?)<\/a>/i)
    if (!anchor) continue
    const url = decodeBingUrl(anchor[1])
    if (!/^https?:\/\//i.test(url)) continue
    const title = stripHtml(anchor[2])
    if (!title) continue
    let content = ""
    const p = block.match(/<p[^>]*>([\s\S]*?)<\/p>/i)
    if (p) content = stripHtml(p[1])
    if (!content) {
      const caption = block.match(/<div class="b_caption"[^>]*>([\s\S]*?)<\/div>/i)
      if (caption) content = stripHtml(caption[1])
    }
    if (content.length > 16000) content = content.slice(0, 16000)
    out.push({ url, title, content, time: {} })
    if (out.length >= limit) break
  }
  return out
}

export default Plugin.define({
  id: "docradar.websearch",
  async setup(ctx) {
    const registration = await ctx.websearch.transform((editor) => {
      editor.add({
        id: PROVIDER_ID,
        name: "Bing HTML (без API-ключа)",
        execute: async ({ query }: { query: string }, { signal }: { signal?: AbortSignal }) => {
          const q = (query ?? "").trim()
          if (!q) return []
          if (q.length > 500) throw new Error("Search query is too long (max 500 characters)")
          const url = `https://www.bing.com/search?q=${encodeURIComponent(q)}&setlang=ru&count=10`
          const response = await fetch(url, {
            signal,
            headers: {
              "User-Agent":
                "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Safari/537.36",
              "Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
              "Accept-Language": "ru-RU,ru;q=0.9,en-US;q=0.8,en;q=0.7",
            },
          })
          if (!response.ok) throw new Error(`Bing search failed: HTTP ${response.status}`)
          return parseBingResults(await response.text(), 8)
        },
      })
      editor.default.set(PROVIDER_ID)
    })
    return () => registration.dispose()
  },
})
