// Theme toggle, mobile docs nav and copy buttons. No dependencies.
document.addEventListener('DOMContentLoaded', function () {
  var root = document.documentElement;

  document.querySelectorAll('[data-theme-toggle]').forEach(function (button) {
    button.addEventListener('click', function () {
      var dark = !root.classList.contains('dark');
      root.classList.toggle('dark', dark);
      localStorage.setItem('darkMode', String(dark));
    });
  });

  // Follow the system setting until the reader picks one.
  matchMedia('(prefers-color-scheme: dark)').addEventListener('change', function (e) {
    if (localStorage.getItem('darkMode') === null) root.classList.toggle('dark', e.matches);
  });

  document.querySelectorAll('[data-nav-select]').forEach(function (select) {
    select.addEventListener('change', function () {
      if (select.value) window.location.href = select.value;
    });
  });

  document.querySelectorAll('.prose pre, .landing-run pre').forEach(function (pre) {
    var button = document.createElement('button');
    button.type = 'button';
    button.className = 'copy-code-btn';
    button.textContent = 'Copy';
    button.addEventListener('click', function () {
      var code = pre.querySelector('code');
      var text = (code ? code.innerText : pre.innerText).replace(/\n$/, '');
      navigator.clipboard.writeText(text).then(function () {
        button.textContent = 'Copied';
      }, function () {
        button.textContent = 'Failed';
      }).then(function () {
        setTimeout(function () { button.textContent = 'Copy'; }, 1500);
      });
    });
    pre.appendChild(button);
  });
});
