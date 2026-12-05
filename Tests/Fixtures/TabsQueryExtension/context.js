document.addEventListener('weft-context-request', async (event) => {
  let result;
  try {
    result = await chrome.runtime.sendMessage({ type: 'context', label: event.detail });
  } catch (error) {
    result = `error: ${error.message}`;
  }
  document.dispatchEvent(new CustomEvent('weft-context-result', { detail: result }));
});
document.addEventListener('weft-discard-request', async (event) => {
  let result;
  try {
    result = await chrome.runtime.sendMessage({ type: 'discard', n: event.detail });
  } catch (error) {
    result = `discard ${event.detail}: error ${error.message}`;
  }
  document.dispatchEvent(new CustomEvent('weft-discard-result', { detail: result }));
});
