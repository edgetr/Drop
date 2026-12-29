const dialog = document.querySelector("dialog");
const steps = [
  ["Bring up Drop", "Open Drop from Applications. Bring it back with Control–Option–D or the stack in the menu bar."],
  ["Convert to MP4", "Drag a MOV into Drop or press ⌘O. Select it with the arrow keys, then click Convert to MP4 or press ⌘Return."],
  ["Find the MP4 copy", "Drop selects Sunset.mp4 and marks it “In Drop”. The original Sunset.mov stays unchanged."],
  ["Save the copy", "Drag the MP4 into a folder, or click Save MP4… (⌘S), choose a folder and click Save copy."],
];
// Let the longest step size the walkthrough, even after text reflows.
const explanation = dialog.querySelector(".explain");
const panels = steps.map(([title, description], index) => {
  const panel = document.createElement("div");
  const heading = document.createElement("h2");
  const body = document.createElement("p");
  heading.id = "demo-title-" + index;
  body.id = "demo-description-" + index;
  heading.textContent = title;
  body.textContent = description;
  panel.append(heading, body);
  return panel;
});
explanation.replaceChildren(...panels);
// Some browsers skip scrollable regions when tabbing. Add a stop only when text overflows.
if (typeof ResizeObserver === "function") {
  new ResizeObserver(() => {
    if (explanation.scrollHeight > explanation.clientHeight) explanation.tabIndex = 0;
    else explanation.removeAttribute("tabindex");
  }).observe(explanation);
}
let step = 0;
function display(index) {
  step = index;
  dialog.dataset.step = index;
  panels.forEach((panel, i) => {
    panel.inert = i !== index;
  });
  dialog.setAttribute("aria-labelledby", "demo-title-" + index);
  dialog.setAttribute("aria-describedby", "demo-description-" + index);
  explanation.scrollTop = 0;
  dialog.querySelector(".sample span").textContent = index === 3 ? "Sunset.mp4" : "Sunset.mov";
  dialog.querySelector(".convert").textContent = index >= 2 ? "Save MP4…" : "Convert to MP4";
  dialog.querySelector(".controls span").textContent = index + 1 + " of " + steps.length;
  const back = dialog.querySelector(".back");
  if (index === 0 && document.activeElement === back) dialog.querySelector(".next").focus();
  back.disabled = index === 0;
  dialog.querySelector(".next").textContent = index === steps.length - 1 ? "Done" : "Next";
}
function next() {
  if (step < steps.length - 1) display(step + 1);
  else dialog.close();
}
document.querySelectorAll("[data-demo]").forEach((button) => {
  if (typeof dialog.showModal !== "function") return;
  button.hidden = false;
  button.addEventListener("click", () => {
    display(0);
    dialog.showModal();
  });
});
dialog.querySelector(".close").onclick = () => dialog.close();
dialog.querySelector(".back").onclick = () => display(step - 1);
dialog.querySelector(".next").onclick = next;
dialog.addEventListener("click", (event) => {
  if (event.target !== dialog) return;
  const { left, top, right, bottom } = dialog.getBoundingClientRect();
  if (event.clientX < left || event.clientX > right || event.clientY < top || event.clientY > bottom)
    dialog.close();
});
dialog.addEventListener("keydown", (event) => {
  if (event.altKey || event.ctrlKey || event.metaKey || event.shiftKey) return;
  if (event.key === "ArrowRight" && step < steps.length - 1) next();
  if (event.key === "ArrowLeft" && step > 0) display(step - 1);
});
const features = [...document.querySelectorAll(".options details")];
const illustrations = document.querySelectorAll(".art");
function linkedFeature() {
  if (location.hash === "#features") return null;
  return features.find((item) => "#" + item.id === location.hash) ?? features[0];
}
// A switch can fire two toggle events. Read the final group state on either one.
function syncFeature() {
  const index = features.findIndex((item) => item.open);
  illustrations.forEach((art, i) => (art.hidden = i !== Math.max(0, index)));
  const current = features[index] ?? null;
  // Restoring a link (or the second toggle event) must not erase Forward.
  if (current !== linkedFeature()) {
    history.pushState(null, "", current ? "#" + current.id : "#features");
  }
}
function openLinked() {
  const linked = linkedFeature();
  features.forEach((item) => (item.open = item === linked));
}
features.forEach((item) => item.addEventListener("toggle", syncFeature));
openLinked();
// Align a direct link after expanding its text. Let history traversal restore scroll.
const initialFeature = linkedFeature();
if (initialFeature && location.hash === "#" + initialFeature.id) {
  initialFeature.scrollIntoView({ behavior: "instant" });
}
addEventListener("hashchange", openLinked);

// Keep a working, version-pinned download if GitHub is unavailable or rate-limits requests.
if (location.protocol === "https:") {
  fetch("https://api.github.com/repos/edgetr/Drop/releases/latest", { credentials: "omit" })
    .then((response) => (response.ok ? response.json() : null))
    .then((release) => {
      const links = document.querySelectorAll("a.primary");
      const pinned = links[0]?.href.match(/\/Drop-(\d+(?:\.\d+)+)\.dmg$/)?.[1];
      const version = release?.tag_name?.match(/^v(\d+(?:\.\d+)+)$/)?.[1];
      // A cached reply can predate the site. Only upgrade to a complete, matching disk image.
      if (!pinned || !version || version.localeCompare(pinned, "en", { numeric: true }) <= 0) return;
      const name = `Drop-${version}.dmg`;
      const url = `https://github.com/edgetr/Drop/releases/download/v${version}/${name}`;
      if (release.assets?.some((asset) => asset?.name === name && asset.browser_download_url === url)) {
        links.forEach((link) => (link.href = url));
      }
    })
    .catch(() => {});
}
