// All amounts are simulated and stored as integer hundredths for this page only.
const byId = id => document.getElementById(id);
const format = amount => (amount / 100).toFixed(2);
const amount = byId('amount');
const tabs = document.querySelectorAll('[data-tab]');
let spent = 0;
let pending = 0;

function clearReview() {
  pending = 0;
  byId('confirm').hidden = true;
  byId('review').textContent = '';
  byId('result').textContent = '';
}

function selectTab(name) {
  clearReview();
  for (const tab of tabs) {
    const active = tab.dataset.tab === name;
    tab.setAttribute('aria-pressed', String(active));
    byId(tab.dataset.tab).hidden = !active;
  }
}
for (const tab of tabs) tab.onclick = () => selectTab(tab.dataset.tab);
selectTab('pay');

amount.oninput = clearReview;
byId('preview').onclick = () => {
  clearReview();
  if (!amount.value || !amount.validity.valid || !/^\d*\.?\d{0,2}$/.test(amount.value)) {
    byId('review').textContent = 'Enter 0.01 to 5.00 Demo Credits with up to two decimal places.';
    return;
  }
  const cents = Math.round(amount.valueAsNumber * 100);
  if (spent + cents > 1000) {
    byId('review').textContent = 'Remaining demo allowance is ' + format(1000 - spent) + ' Demo Credits.';
    return;
  }
  pending = cents;
  byId('review').textContent = 'Send ' + format(pending) + ' Demo Credits to the demo merchant?';
  byId('confirm').hidden = false;
};

byId('confirm').onclick = () => {
  if (!pending) return;
  spent += pending;
  byId('spend').textContent = format(10000 - spent);
  byId('total').textContent = format(60000 - spent) + ' Demo Credits';
  const item = document.createElement('li');
  item.textContent = 'Simulated payment of ' + format(pending) + ' Demo Credits';
  byId('activity').append(item);
  clearReview();
  byId('result').textContent = 'Demo payment complete. No real funds moved.';
};

byId('vote').onclick = () => {
  byId('vote').disabled = true;
  byId('voteResult').textContent = 'Demo vote recorded on this page.';
};
byId('reset').onclick = () => location.reload();
