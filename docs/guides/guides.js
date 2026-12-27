(function () {
  function copyText(text) {
    if (navigator.clipboard && window.isSecureContext) {
      return navigator.clipboard.writeText(text);
    }
    return new Promise(function (resolve, reject) {
      var ta = document.createElement("textarea");
      ta.value = text;
      ta.setAttribute("readonly", "");
      ta.style.position = "fixed";
      ta.style.opacity = "0";
      document.body.appendChild(ta);
      ta.select();
      try {
        document.execCommand("copy");
        resolve();
      } catch (err) {
        reject(err);
      }
      document.body.removeChild(ta);
    });
  }

  document.querySelectorAll(".snippet .copy-btn").forEach(function (btn) {
    btn.addEventListener("click", function () {
      var snippet = btn.closest(".snippet");
      var code = snippet ? snippet.querySelector("pre code") : null;
      var text = code ? code.textContent : "";
      if (!text) return;
      var label = btn.querySelector("span");
      var original = label ? label.textContent : "Copy";
      copyText(text).then(
        function () {
          if (label) label.textContent = "Copied";
          btn.classList.add("copied");
          clearTimeout(btn._timer);
          btn._timer = setTimeout(function () {
            if (label) label.textContent = original;
            btn.classList.remove("copied");
          }, 1600);
        },
        function () {
          if (label) label.textContent = "Press Ctrl+C";
          clearTimeout(btn._timer);
          btn._timer = setTimeout(function () {
            if (label) label.textContent = original;
          }, 1600);
        }
      );
    });
  });
})();
