import SwiftWebStyle

enum NativePresentationStyle {
    static let css = """
    /* SwiftWeb native presentation */
    .swui-transition:has(> :is([popover], details)),
    .swui-transition:has(> .swui-animation-scope > :is([popover], details)) {
      display: contents;
    }
    @media (prefers-reduced-motion: no-preference) {
      :is(.swui-animation-scope, .swui-transition) :is([popover], details, .swui-hover-popover) {
        --swui-presentation-timing: var(--swui-presentation-animation, var(--swui-animation, var(--swui-transition, 0s)));
        --swui-presentation-enter-opacity: var(--swui-enter-opacity, 0);
        --swui-presentation-exit-opacity: var(--swui-exit-opacity, 0);
      }
      .swui-transition :is([popover], details) {
        --swui-presentation-enter-opacity: var(--swui-enter-opacity, 1);
        --swui-presentation-exit-opacity: var(--swui-exit-opacity, 1);
      }
      :is(.swui-animation-scope, .swui-transition) [popover] {
        opacity: var(--swui-presentation-exit-opacity);
        transition: opacity var(--swui-presentation-timing), display var(--swui-presentation-timing) allow-discrete, overlay var(--swui-presentation-timing) allow-discrete;
      }
      :is(.swui-animation-scope, .swui-transition) [popover]:popover-open { opacity: 1; }
      :is(.swui-animation-scope, .swui-transition) [popover]:not(:popover-open) { pointer-events: none; }
      :is(.swui-animation-scope, .swui-transition) [popover] > *,
      :is(.swui-animation-scope, .swui-transition) details > :not(summary) {
        transform: var(--swui-exit-transform, none);
        transform-origin: var(--swui-presentation-origin, center);
        transition: transform var(--swui-presentation-timing);
      }
      :is(.swui-animation-scope, .swui-transition) [popover]:popover-open > *,
      :is(.swui-animation-scope, .swui-transition) details[open] > :not(summary) { transform: none; }
      :is(.swui-animation-scope, .swui-transition) details:not([open]) > :not(summary) { pointer-events: none; }
      :is(.swui-animation-scope, .swui-transition) .swui-hover-popover {
        transition: opacity var(--swui-presentation-timing), visibility var(--swui-presentation-timing) allow-discrete;
      }
      @supports selector(::details-content) {
        :is(.swui-animation-scope, .swui-transition) details::details-content {
          opacity: var(--swui-presentation-exit-opacity);
          transition: opacity var(--swui-presentation-timing), content-visibility var(--swui-presentation-timing) allow-discrete;
        }
        :is(.swui-animation-scope, .swui-transition) details[open]::details-content { opacity: 1; }
        :is(.swui-animation-scope, .swui-transition) details:not([open])::details-content { pointer-events: none; }
        @supports (interpolate-size: allow-keywords) {
          :is(.swui-animation-scope, .swui-transition) .swui-disclosure-group { interpolate-size: allow-keywords; }
          :is(.swui-animation-scope, .swui-transition) .swui-disclosure-group::details-content {
            block-size: 0;
            overflow: clip;
            transition: block-size var(--swui-presentation-timing), opacity var(--swui-presentation-timing), content-visibility var(--swui-presentation-timing) allow-discrete;
          }
          :is(.swui-animation-scope, .swui-transition) .swui-disclosure-group[open]::details-content { block-size: auto; }
        }
      }
      .swui-transition.swui-exiting > [popover]:popover-open { opacity: var(--swui-presentation-exit-opacity); }
      .swui-transition.swui-exiting > [popover]:popover-open > * { transform: var(--swui-exit-transform, none); }
      .swui-transition.swui-exiting > details > :not(summary) { transform: var(--swui-exit-transform, none); }
      @supports selector(::details-content) {
        .swui-transition.swui-exiting > details[open]::details-content { opacity: var(--swui-presentation-exit-opacity); }
      }
      @starting-style {
        :is(.swui-animation-scope, .swui-transition) [popover]:popover-open { opacity: var(--swui-presentation-enter-opacity); }
        :is(.swui-animation-scope, .swui-transition) [popover]:popover-open > *,
        :is(.swui-animation-scope, .swui-transition) details[open] > :not(summary) { transform: var(--swui-enter-transform, none); }
      }
    }
    @media (prefers-reduced-motion: reduce) {
      :is(.swui-animation-scope, .swui-transition) :is([popover], details, .swui-hover-popover),
      :is(.swui-animation-scope, .swui-transition) :is([popover], details) > * {
        transition-duration: 0s !important;
        transition-delay: 0s !important;
      }
      @supports selector(::details-content) {
        :is(.swui-animation-scope, .swui-transition) details::details-content {
          transition-duration: 0s !important;
          transition-delay: 0s !important;
        }
      }
    }
    """
}
