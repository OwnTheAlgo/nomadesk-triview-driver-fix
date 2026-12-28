(function () {
  var PAGE_URL = "https://ownthealgo.github.io/nomadesk-triview-driver-fix/";
  var INSTALL_COMMAND =
    'triview_installer="$(mktemp -t triview-install)" && curl -fsSL https://ownthealgo.github.io/nomadesk-triview-driver-fix/install.sh -o "$triview_installer" && bash "$triview_installer"';

  var fallbackRepos = [
    { name: "MoonShotKIMIK3", description: "Open Frontier Intelligence", html_url: "https://github.com/OwnTheAlgo/MoonShotKIMIK3" },
    { name: "buzz", description: "A hive mind communication platform", html_url: "https://github.com/OwnTheAlgo/buzz" },
    { name: "AP2", description: "Building a Secure and Interoperable Future for AI-Driven Payments", html_url: "https://github.com/OwnTheAlgo/AP2" },
    { name: "otah-cal-diy", description: "Scheduling infrastructure for absolutely everyone", html_url: "https://github.com/OwnTheAlgo/otah-cal-diy" },
    { name: "ota-tutorial-media", description: "Public images linked from Tutorial.Coach drafts", html_url: "https://github.com/OwnTheAlgo/ota-tutorial-media" },
    { name: "crsbot", description: "Open-source Grok Bot alternative", html_url: "https://github.com/OwnTheAlgo/crsbot" },
    { name: "OTA-Agent-Play", description: "Playwright web testing and automation", html_url: "https://github.com/OwnTheAlgo/OTA-Agent-Play" }
  ];

  function $(id) { return document.getElementById(id); }

  function detect() {
    var ua = navigator.userAgent || "";
    var plat = (navigator.userAgentData && navigator.userAgentData.platform) || navigator.platform || "";
    var touch = navigator.maxTouchPoints || 0;
    var iphone = /iPhone|iPod/.test(ua);
    var ipad = /iPad/.test(ua) || (plat === "MacIntel" && touch > 1);
    var android = /Android/.test(ua);
    var phone = iphone || ipad || android || (/Mobile/.test(ua) && !/Windows/.test(ua));
    var win = /Win/.test(plat) || /Windows/.test(ua);
    var mac = !phone && (/Mac/.test(plat) || /Macintosh/.test(ua));
    return { phone: phone, win: win && !phone, mac: mac };
  }

  function show(el, on) {
    if (!el) return;
    el.hidden = !on;
  }

  function setStatus(id, text) {
    var el = $(id);
    if (el) el.textContent = text;
  }

  function copyText(text, statusId) {
    function ok() { setStatus(statusId, "Copied. You can paste it now."); }
    function fail() { setStatus(statusId, "Press and hold the link or command to copy it."); }
    if (navigator.clipboard && window.isSecureContext) {
      navigator.clipboard.writeText(text).then(ok, fallback);
    } else {
      fallback();
    }
    function fallback() {
      var area = document.createElement("textarea");
      area.value = text;
      area.setAttribute("readonly", "");
      area.style.position = "fixed";
      area.style.opacity = "0";
      document.body.appendChild(area);
      area.select();
      try {
        document.execCommand("copy") ? ok() : fail();
      } catch (e) {
        fail();
      }
      area.remove();
    }
  }

  function applyOs(os, phone) {
    show($("phone-panel"), phone);
    show($("setup"), os === "mac");
    show($("windows"), os === "win");
  }

  function renderRepos(repos) {
    var list = $("repo-list");
    if (!list) return;
    list.innerHTML = "";
    repos.forEach(function (repo) {
      var item = document.createElement("li");
      var link = document.createElement("a");
      link.href = repo.html_url;
      link.textContent = repo.name;
      item.appendChild(link);
      item.appendChild(document.createTextNode(" — " + (repo.description || "Public repository")));
      list.appendChild(item);
    });
  }

  function loadRepos() {
    renderRepos(fallbackRepos);
    if (!window.fetch) return;
    fetch("https://api.github.com/orgs/OwnTheAlgo/repos?per_page=100&sort=full_name")
      .then(function (res) {
        if (!res.ok) throw new Error("github");
        return res.json();
      })
      .then(function (data) {
        if (!Array.isArray(data) || !data.length) throw new Error("empty");
        var repos = data.filter(function (repo) {
          return repo && !repo.private && repo.name !== "nomadesk-triview-driver-fix";
        });
        if (!repos.length) throw new Error("empty");
        renderRepos(repos);
      })
      .catch(function () {
        renderRepos(fallbackRepos);
      });
  }

  var device = detect();
  var chosen = device.mac ? "mac" : device.win ? "win" : null;
  applyOs(chosen, device.phone);

  document.querySelectorAll("[data-os]").forEach(function (btn) {
    btn.addEventListener("click", function () {
      chosen = btn.getAttribute("data-os");
      applyOs(chosen, device.phone);
      var target = chosen === "win" ? $("windows") : $("setup");
      if (target) target.scrollIntoView({ behavior: "smooth", block: "start" });
    });
  });

  var copyLink = $("copy-link");
  if (copyLink) copyLink.addEventListener("click", function () { copyText(PAGE_URL, "copy-status"); });

  var shareLink = $("share-link");
  if (shareLink) {
    if (!navigator.share) shareLink.hidden = true;
    shareLink.addEventListener("click", function () {
      if (navigator.share) {
        navigator.share({ title: "TriView setup", url: PAGE_URL }).catch(function () {
          copyText(PAGE_URL, "copy-status");
        });
      } else {
        copyText(PAGE_URL, "copy-status");
      }
    });
  }

  var copyCommand = $("copy-command");
  if (copyCommand) copyCommand.addEventListener("click", function () { copyText(INSTALL_COMMAND, "command-status"); });

  loadRepos();
})();
