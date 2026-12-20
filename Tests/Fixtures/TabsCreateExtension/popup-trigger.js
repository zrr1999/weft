const action = new URL(location.href).searchParams.get('n');
if (action === 'pane-badge') {
  chrome.runtime.sendMessage('page-badge').catch(console.error);
  addEventListener('hashchange', () => chrome.runtime.sendMessage('page-badge-changed').catch(console.error));
}
if (action === 'popup-window' || action === 'popup-fullscreen' || action === 'close-popup' || action === 'badge'
    || action === 'settings-popup-worker' || action === 'settings-popup-runtime' || action === 'settings-popup-close') {
  chrome.runtime.sendMessage(action).catch(console.error);
}
