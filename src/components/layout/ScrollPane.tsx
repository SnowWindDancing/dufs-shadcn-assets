import { useCallback, useEffect, useRef, useState, type HTMLAttributes, type RefObject } from "react"
import { cn } from "@/lib/utils"

interface ScrollPaneProps extends HTMLAttributes<HTMLDivElement> {
  /** 暴露内部实际滚动的元素，便于外部监听或控制滚动位置 */
  viewportRef?: RefObject<HTMLDivElement | null>
}

interface ThumbMetrics {
  height: number
  top: number
}

/**
 * 可滚动容器 + 始终可见的竖向滚动指示条。
 * 浏览器（尤其 Linux/Chrome）的 overlay scrollbar 会自动隐藏，
 * 这里用自绘的细滚动条保证任何环境下都能看到滚动进度。
 */
export function ScrollPane({ className, children, viewportRef, onScroll, ...props }: ScrollPaneProps) {
  const localRef = useRef<HTMLDivElement>(null)
  const [metrics, setMetrics] = useState<ThumbMetrics | null>(null)

  const setRef = useCallback((node: HTMLDivElement | null) => {
    localRef.current = node
    if (viewportRef) viewportRef.current = node
  }, [viewportRef])

  const sync = useCallback(() => {
    const el = localRef.current
    if (!el) return
    const { scrollTop, scrollHeight, clientHeight } = el
    if (scrollHeight <= clientHeight + 2) {
      setMetrics(null)
      return
    }
    const height = Math.max(24, (clientHeight / scrollHeight) * clientHeight)
    const maxScroll = scrollHeight - clientHeight
    const top = (scrollTop / maxScroll) * (clientHeight - height)
    setMetrics({ height, top })
  }, [])

  useEffect(() => {
    const el = localRef.current
    if (!el) return
    sync()

    const observer = new ResizeObserver(sync)
    observer.observe(el)
    if (el.firstElementChild) observer.observe(el.firstElementChild)
    return () => observer.disconnect()
  }, [sync])

  const handleThumbPointerDown = (e: React.PointerEvent<HTMLDivElement>) => {
    const el = localRef.current
    if (!el || !metrics) return
    e.preventDefault()

    const startY = e.clientY
    const startTop = el.scrollTop
    const maxScroll = el.scrollHeight - el.clientHeight
    const trackSpace = Math.max(1, el.clientHeight - metrics.height)
    const ratio = maxScroll / trackSpace

    const onMove = (ev: PointerEvent) => {
      el.scrollTop = startTop + (ev.clientY - startY) * ratio
    }
    const onUp = () => {
      window.removeEventListener("pointermove", onMove)
      window.removeEventListener("pointerup", onUp)
    }
    window.addEventListener("pointermove", onMove)
    window.addEventListener("pointerup", onUp)
  }

  return (
    <div className="relative h-full min-h-0">
      <div
        ref={setRef}
        onScroll={(e) => { sync(); onScroll?.(e) }}
        className={cn("scroll-pane h-full overflow-auto", className)}
        {...props}
      >
        {children}
      </div>
      {metrics && (
        <div className="pointer-events-none absolute right-0 top-0 z-10 h-full w-2.5">
          <div
            onPointerDown={handleThumbPointerDown}
            className="scroll-pane-thumb pointer-events-auto absolute right-0.5 w-1.5 rounded-full transition-colors"
            style={{ height: metrics.height, transform: `translateY(${metrics.top}px)` }}
          />
        </div>
      )}
    </div>
  )
}
