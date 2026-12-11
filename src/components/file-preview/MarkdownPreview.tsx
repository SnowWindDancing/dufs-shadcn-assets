import { useEffect, useMemo, useRef, useState } from "react"
import ReactMarkdown from "react-markdown"
import remarkGfm from "remark-gfm"
import hljs from "highlight.js"
import { injectHljsTheme } from "@glitchoff/markify"
import { fetchFileContent } from "@/api/dufs"
import { ScrollPane } from "@/components/layout/ScrollPane"
import { cn } from "@/lib/utils"
import { ListTree, PanelRightClose, PanelRightOpen } from "lucide-react"

const TOC_MIN_WIDTH = 160
const TOC_MAX_WIDTH = 480
const TOC_DEFAULT_WIDTH = 224
const TOC_OPEN_KEY = "md-toc-open"
const TOC_WIDTH_KEY = "md-toc-width"

function readTocOpen(): boolean {
  try {
    return localStorage.getItem(TOC_OPEN_KEY) !== "0"
  } catch {
    return true
  }
}

function readTocWidth(): number {
  try {
    const saved = Number(localStorage.getItem(TOC_WIDTH_KEY))
    if (saved >= TOC_MIN_WIDTH) return Math.min(saved, TOC_MAX_WIDTH)
  } catch {}
  return TOC_DEFAULT_WIDTH
}

interface TocItem {
  id: string
  text: string
  level: number
}

function slugify(text: string): string {
  return text
    .trim()
    .toLowerCase()
    .replace(/<[^>]+>/g, "")
    .replace(/[^\p{L}\p{N}\s-]/gu, "")
    .replace(/\s+/g, "-")
}

interface Props {
  filePath: string
}

export function MarkdownPreview({ filePath }: Props) {
  const [content, setContent] = useState<string | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [toc, setToc] = useState<TocItem[]>([])
  const [activeId, setActiveId] = useState<string>("")
  const [tocOpen, setTocOpen] = useState(readTocOpen)
  const [tocWidth, setTocWidth] = useState(readTocWidth)
  const scrollRef = useRef<HTMLDivElement>(null)
  const articleRef = useRef<HTMLElement>(null)

  useEffect(() => {
    try { localStorage.setItem(TOC_OPEN_KEY, tocOpen ? "1" : "0") } catch {}
  }, [tocOpen])

  useEffect(() => {
    try { localStorage.setItem(TOC_WIDTH_KEY, String(tocWidth)) } catch {}
  }, [tocWidth])

  const handleResizeStart = (e: React.PointerEvent<HTMLDivElement>) => {
    e.preventDefault()
    const startX = e.clientX
    const startWidth = tocWidth
    const maxWidth = Math.min(TOC_MAX_WIDTH, Math.floor(window.innerWidth * 0.6))
    const prevCursor = document.body.style.cursor
    const prevSelect = document.body.style.userSelect
    document.body.style.cursor = "col-resize"
    document.body.style.userSelect = "none"

    const onMove = (ev: PointerEvent) => {
      setTocWidth(Math.min(maxWidth, Math.max(TOC_MIN_WIDTH, startWidth - (ev.clientX - startX))))
    }
    const onUp = () => {
      document.body.style.cursor = prevCursor
      document.body.style.userSelect = prevSelect
      window.removeEventListener("pointermove", onMove)
      window.removeEventListener("pointerup", onUp)
    }
    window.addEventListener("pointermove", onMove)
    window.addEventListener("pointerup", onUp)
  }

  useEffect(() => {
    setContent(null)
    setError(null)
    setToc([])
    setActiveId("")
    fetchFileContent(filePath)
      .then(setContent)
      .catch(err => setError(err.message))
  }, [filePath])

  useEffect(() => {
    const isDark = document.documentElement.classList.contains("dark")
    injectHljsTheme(isDark ? "dark" : "light")
  }, [])

  const components = useMemo(() => ({
    a: ({ href, children, node: _node, ...props }: any) => (
      <a
        {...props}
        href={href}
        target={href?.startsWith("#") ? undefined : "_blank"}
        rel="noreferrer"
      >
        {children}
      </a>
    ),
    code: ({ className, children, node: _node, ...props }: any) => {
      const text = String(children ?? "").replace(/\n$/, "")
      const match = /language-([\w-]+)/.exec(className || "")
      const isBlock = !!className || text.includes("\n")
      if (isBlock) {
        const lang = match?.[1]
        const html = lang && hljs.getLanguage(lang)
          ? hljs.highlight(text, { language: lang }).value
          : hljs.highlightAuto(text).value
        return (
          <code
            {...props}
            className={cn("hljs", className)}
            dangerouslySetInnerHTML={{ __html: html }}
          />
        )
      }
      return <code {...props} className={className}>{children}</code>
    },
  }), [])

  // 渲染完成后从 DOM 生成目录，并为标题写入锚点 id
  useEffect(() => {
    if (content === null) return
    const article = articleRef.current
    if (!article) return

    const seen = new Map<string, number>()
    const items: TocItem[] = []
    article.querySelectorAll<HTMLElement>("h1, h2, h3, h4, h5, h6").forEach(heading => {
      const text = heading.textContent?.trim() || ""
      if (!text) return
      const base = slugify(text) || "section"
      const count = seen.get(base) ?? 0
      seen.set(base, count + 1)
      const id = count > 0 ? `${base}-${count}` : base
      heading.id = id
      items.push({ id, text, level: Number(heading.tagName[1]) })
    })
    setToc(items)
  }, [content])

  // 根据滚动位置高亮当前章节
  useEffect(() => {
    const scroller = scrollRef.current
    if (!scroller || toc.length === 0) return

    let raf = 0
    const update = () => {
      const offset = scroller.getBoundingClientRect().top + 80
      let current = toc[0]?.id ?? ""
      for (const item of toc) {
        const el = document.getElementById(item.id)
        if (!el) continue
        if (el.getBoundingClientRect().top <= offset) current = item.id
        else break
      }
      setActiveId(current)
    }
    const onScroll = () => {
      cancelAnimationFrame(raf)
      raf = requestAnimationFrame(update)
    }

    update()
    scroller.addEventListener("scroll", onScroll, { passive: true })
    return () => {
      scroller.removeEventListener("scroll", onScroll)
      cancelAnimationFrame(raf)
    }
  }, [toc])

  if (error) return <div className="p-4 text-sm text-destructive">Failed to load: {error}</div>
  if (content === null) return <div className="p-4 text-sm text-muted-foreground">Loading...</div>

  return (
    <div className="relative flex h-full min-h-0">
      <div className="flex-1 min-w-0">
        <ScrollPane viewportRef={scrollRef} className="overflow-x-hidden">
          <div className="mx-auto max-w-3xl px-6 py-6">
          <article
            ref={articleRef}
            className="prose prose-neutral dark:prose-invert max-w-none
              prose-headings:scroll-mt-6 prose-headings:font-semibold
              prose-h1:text-2xl prose-h2:text-xl prose-h3:text-lg
              prose-p:my-3 prose-pre:my-4 prose-pre:bg-muted prose-pre:border prose-pre:border-border
              prose-code:before:content-none prose-code:after:content-none
              prose-code:bg-muted prose-code:px-1 prose-code:py-0.5 prose-code:rounded prose-code:text-[0.85em]
              prose-pre:prose-code:bg-transparent prose-pre:prose-code:p-0
              prose-a:text-blue-600 dark:prose-a:text-blue-400
              prose-table:text-sm prose-img:rounded-lg"
          >
            <ReactMarkdown remarkPlugins={[remarkGfm]} components={components}>
              {content}
            </ReactMarkdown>
          </article>
          </div>
        </ScrollPane>
      </div>

      {toc.length > 0 && tocOpen && (
        <aside
          style={{ width: tocWidth }}
          className="hidden lg:flex relative shrink-0 flex-col border-l border-border/40 bg-background/60"
        >
          <div
            role="separator"
            aria-orientation="vertical"
            aria-label="Resize outline"
            title="拖动调整宽度，双击恢复默认"
            onPointerDown={handleResizeStart}
            onDoubleClick={() => setTocWidth(TOC_DEFAULT_WIDTH)}
            className="group absolute left-0 top-0 z-10 h-full w-2 -translate-x-1/2 cursor-col-resize touch-none"
          >
            <div className="mx-auto h-full w-px bg-transparent transition-colors group-hover:bg-border" />
          </div>

          <div className="flex items-center gap-2 px-3 py-3 text-xs font-medium uppercase tracking-wider text-muted-foreground border-b border-border/40 shrink-0">
            <ListTree className="size-3.5 shrink-0" />
            <span className="flex-1 truncate">On this page</span>
            <button
              onClick={() => setTocOpen(false)}
              className="p-1 -mr-1 rounded-sm hover:bg-muted hover:text-foreground transition-colors shrink-0"
              title="Collapse outline"
            >
              <PanelRightClose className="size-3.5" />
            </button>
          </div>
          <nav className="flex-1 overflow-y-auto py-2">
            {toc.map(item => (
              <a
                key={item.id}
                href={`#${item.id}`}
                title={item.text}
                onClick={(e) => {
                  e.preventDefault()
                  document.getElementById(item.id)?.scrollIntoView({ behavior: "smooth", block: "start" })
                }}
                className={cn(
                  "block truncate border-l-2 py-1 pr-3 text-sm transition-colors",
                  item.level >= 4 && "text-[13px]",
                  activeId === item.id
                    ? "border-foreground text-foreground font-medium"
                    : "border-transparent text-muted-foreground hover:text-foreground hover:border-border"
                )}
                style={{ paddingLeft: `${(Math.min(item.level, 4) - 1) * 12 + 16}px` }}
              >
                {item.text}
              </a>
            ))}
          </nav>
        </aside>
      )}

      {toc.length > 0 && !tocOpen && (
        <button
          onClick={() => setTocOpen(true)}
          className="hidden lg:flex absolute right-3 top-3 z-20 items-center gap-1.5 rounded-md border border-border/60 bg-background/90 px-2 py-1 text-xs text-muted-foreground shadow-sm backdrop-blur transition-colors hover:text-foreground"
          title="Show outline"
        >
          <PanelRightOpen className="size-3.5" />
          Outline
        </button>
      )}
    </div>
  )
}
