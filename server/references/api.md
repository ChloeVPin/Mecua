# API reference

The calls you need most. The documentation returned by your first call is complete and always current: prefer it. Variables keep their values between calls.

## Entry points

```javascript
await cua.getState();                                                             // what is open
let app = await cua.getApp("Calculator");                                         // name, bundle ID or path
let tab = await cua.getTab({ url: "https://example.com" }, { browser: "chrome" });  // a tab that is open
let tab = await cua.createBrowserTab("chrome", "https://example.com", { sessionName: "🔎 Task" });
```

## Observe

| To get | Call |
| --- | --- |
| The state, as changes since the last one | `await app.getAXState()` |
| The whole state | `await app.getAXState({ disableDiffing: true })` |
| A picture | `await app.getScreenshot()` |
| Both | `await app.getAXStateAndScreenshot()` |
| Apps and their windows | `await cua.listApps()` |
| Browsers and tabs | `await cua.listBrowsers()`, `await cua.listTabs({ browser: "chrome" })` |

These show their result by themselves. Use `nodeRepl.write(value)` for other values and `await nodeRepl.emitImage(bytes)` for other images. After only a screenshot, get the whole state before you use element numbers.

## Act

| To | Call |
| --- | --- |
| Click an element, or a point in the last screenshot | `await app.click(12)`, `await app.click([320, 240])` |
| Type where the focus is | `await app.typeText("hello")` |
| Paste, then restore the clipboard | `await app.paste("hello")` |
| Press a key or shortcut | `await app.pressKey("Return")`, `await app.pressKey("super+s")` |
| Set a field directly | `await app.setValue(12, "hello")` |
| Use one of the "Secondary Actions" a state lists | `await app.performSecondaryAction(12, "close tab")` |
| Scroll or drag | `await app.scroll(12, "down", 1)`, `await app.drag([100, 100], [200, 200])` |
| Type or press in a browser tab | `await tab.typeText(12, "hello")`, `await tab.pressKey(null, "Return")` |

To replace what a field says, use `setValue`. If you type instead, press `BackSpace` between `super+a` and `typeText`: without it a capital first letter sometimes gets lost.

For a drop-down menu, click it, read the state, and click the entry in the next call. The element numbers change when it opens.

In a tab, the first argument is the element, or `null` for whatever has focus. Pasting in a tab does not restore the clipboard.

## Not on macOS, or not yours

- `cua.listWindows` is for Linux and Windows. Here, use the windows in the app's state.
- Use only the browsers that `listBrowsers` returns. A browser that isn't there can still be used as an app with `getApp`.
- `js_reset` clears your variables. It doesn't close apps or tabs.
- `js_add_node_module_dir` isn't needed, and `turn_ended` belongs to the host. Don't call either.
