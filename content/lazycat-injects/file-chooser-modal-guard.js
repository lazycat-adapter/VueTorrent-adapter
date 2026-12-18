(() => {
  if (typeof window === "undefined" || typeof document === "undefined") return;
  if (window.__lzcChooserModalIsolation) return;
  window.__lzcChooserModalIsolation = true;

  const isChooserHost = (node) =>
    Boolean(
      node &&
      node.nodeType === 1 &&
      node.style?.zIndex === "2147483647" &&
      node.shadowRoot?.querySelector(".overlay > .dialog[role='dialog'][aria-modal='true'] > .picker"),
    );

  const isFromChooser = (node) =>
    isChooserHost(node) ||
    Boolean(node && typeof node.getRootNode === "function" && isChooserHost(node.getRootNode()?.host));

  const getOpenChooserHost = () => {
    const children = document.documentElement?.children;
    if (!children) return null;
    for (let i = children.length - 1; i >= 0; i -= 1) {
      if (isChooserHost(children[i])) return children[i];
    }
    return null;
  };

  const root = document.documentElement;
  if (root) {
    for (const type of [
      "pointerdown",
      "pointerup",
      "mousedown",
      "mouseup",
      "touchstart",
      "touchend",
      "click",
      "focusin",
      "focusout",
      "contextmenu",
    ]) {
      root.addEventListener(type, (event) => {
        if (isFromChooser(event.target)) {
          event.stopPropagation();
        }
      });
    }
  }

  window.addEventListener(
    "focusout",
    (event) => {
      if (isFromChooser(event.relatedTarget) || isFromChooser(event.target)) {
        event.stopImmediatePropagation();
      }
    },
    true,
  );

  window.addEventListener(
    "keydown",
    (event) => {
      if (event.key !== "Escape") return;
      const host = getOpenChooserHost();
      if (!host) return;
      event.preventDefault();
      event.stopImmediatePropagation();
      host.shadowRoot?.querySelector(".close")?.click();
    },
    true,
  );
})();
