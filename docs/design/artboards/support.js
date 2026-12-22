// Shows an artboard in a browser. The two prototypes (OneClickDate, MacInbox)
// extend DCLogic with their behaviour, which isn't run here.
window.DCLogic = class {};
document.addEventListener('DOMContentLoaded', () => {
  document.querySelectorAll('helmet').forEach(e => { e.style.display = 'none'; });
  document.querySelectorAll('x-dc').forEach(e => { e.style.display = 'block'; });
});
