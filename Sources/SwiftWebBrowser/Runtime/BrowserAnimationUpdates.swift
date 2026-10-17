/// Browser interpolation for update-scoped DOM changes, without frame callbacks.
enum BrowserAnimationUpdates {
    static let source = #"""
    const swiftWebOwnedEffects = new WeakMap();
    let swiftWebMotionSequence = 0;
    window.__swiftWebBeginDOMUpdate = (roots, descriptors, timing) => {
      const changed = new Map();
      for (const [scope, revision, css] of descriptors) {
        if (scope.getAttribute("data-swui-animation-revision") !== revision) changed.set(scope, css);
      }
      const reduced = matchMedia("(prefers-reduced-motion: reduce)").matches;
      const elements = new Set();
      const collect = () => {
        for (let root of roots) {
          if (!(root instanceof Element)) root = root.parentElement;
          if (!root) continue;
          elements.add(root);
          for (const element of root.querySelectorAll("*")) elements.add(element);
        }
      };
      collect();
      const records = [];
      const sequence = ++swiftWebMotionSequence;
      const sheet = document.createElement("style");
      sheet.setAttribute("data-swui-update-style", "");
      const policy = element => {
        if (reduced) return "0s";
        for (let scope = element; scope; scope = scope.parentElement) {
          if (changed.has(scope)) return changed.get(scope);
        }
        return timing || "0s";
      };
      let rules = "";
      for (const element of elements) {
        const oldValues = {};
        const computed = getComputedStyle(element);
        for (const effect of swiftWebOwnedEffects.get(element) || []) {
          for (const frame of effect.effect.getKeyframes()) {
            for (const key of Object.keys(frame)) {
              if (!["offset", "computedOffset", "easing", "composite"].includes(key)) oldValues[key] = computed[key];
            }
          }
          effect.cancel();
        }
        swiftWebOwnedEffects.delete(element);
        const token = `${sequence}-${records.length}`;
        const css = policy(element);
        if (!CSS.supports("transition", `all ${css}`)) throw new Error("Invalid SwiftWeb animation timing");
        records.push({element, oldValues, before: new Set(element.getAnimations())});
        element.setAttribute("data-swui-motion-target", token);
        rules += `[data-swui-motion-target="${token}"] { transition: all ${css} allow-discrete !important; --swui-presentation-timing: ${css} !important; --swui-transition: ${css}; }\n`;
      }
      sheet.textContent = rules;
      document.head.append(sheet);
      for (const record of records) {
        record.element.getBoundingClientRect();
        const computed = getComputedStyle(record.element);
        record.duration = parseFloat(computed.transitionDuration) * 1000;
        record.delay = parseFloat(computed.transitionDelay) * 1000;
      }
      let finished = false;
      return () => {
        if (finished) return;
        finished = true;
        try {
          collect();
          const previous = new Map(records.map(record => [record.element, record]));
          for (const element of elements) {
            getComputedStyle(element).opacity;
            const record = previous.get(element);
            for (const effect of element.getAnimations()) {
              if (!(effect instanceof CSSTransition) || record?.before.has(effect) || effect.effect.target !== element) continue;
              if (reduced) { effect.cancel(); continue; }
              const frames = effect.effect.getKeyframes().map(frame => ({...frame}));
              if (record && frames.length) {
                for (const key of Object.keys(record.oldValues)) {
                  if (key in frames[0]) frames[0][key] = record.oldValues[key];
                }
              }
              const options = {...effect.effect.getTiming(), fill: "backwards"};
              if (record) {
                options.duration = record.duration;
                options.delay = record.delay;
              }
              if (effect.effect.pseudoElement) options.pseudoElement = effect.effect.pseudoElement;
              const owned = element.animate(frames, options);
              effect.cancel();
              let active = swiftWebOwnedEffects.get(element);
              if (!active) swiftWebOwnedEffects.set(element, active = new Set());
              active.add(owned);
              owned.finished.then(() => active.delete(owned), () => active.delete(owned));
            }
          }
        } finally {
          for (const {element} of records) element.removeAttribute("data-swui-motion-target");
          sheet.remove();
        }
      };
    };

    function synchronizeBoundPopovers(root = document) {
      const panels = [...root.querySelectorAll("[popover][data-swui-presented]")];
      if (root instanceof Element && root.matches("[popover][data-swui-presented]")) panels.unshift(root);
      for (const panel of panels) {
        const desired = panel.getAttribute("data-swui-presented") === "true";
        if (desired === panel.matches(":popover-open")) continue;
        if (desired) {
          const source = panel.closest(".swui-bound-popover-anchor")?.firstElementChild;
          panel.showPopover(source ? {source} : undefined);
        } else panel.hidePopover();
      }
    }
    window.__swiftWebSynchronizePresentations = synchronizeBoundPopovers;
    """#
}
