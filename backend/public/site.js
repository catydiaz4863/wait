// Android (Y3): TestFlight only works on iPhone, so on an Android phone every "Join the
// beta" button points to the "Notify me" box instead, and the iPhone panel is hidden.
(function () {
  if (!/android/i.test(navigator.userAgent)) return;
  document.documentElement.classList.add("is-android");
  function swap() {
    var links = document.querySelectorAll('a[href="#get"], a[href="/#get"], a[href^="https://testflight.apple.com/"]');
    for (var i = 0; i < links.length; i++) {
      var link = links[i];
      link.setAttribute("href", "/#android");
      var big = link.querySelector("b");
      var small = link.querySelector("small");
      if (big) big.textContent = "Get notified";
      if (small) small.textContent = "Android is coming";
      if (!big) link.textContent = "Get notified";
    }
  }
  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", swap);
  else swap();
})();
