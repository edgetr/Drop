const dialog = document.querySelector("dialog");
const steps = [
  ["Shake while dragging", "Start dragging a photo or video, then shake the pointer. Drop appears beside it."],
  ["Drop the file", "Let go over the Drop window. You can add more files from other folders."],
  ["Convert it", "Click Convert to MP4. The copy appears below your original."],
  ["Drag the copy out", "Drag it into a folder, an email or a chat, or click Save MP4."],
];
// Let the longest step size the walkthrough, even after text reflows.
const explanation = dialog.querySelector(".explain");
const panels = steps.map(([title, description], index) => {
  const panel = document.createElement("div");
  const heading = document.createElement("h2");
  const body = document.createElement("p");
  heading.id = "demo-title-" + index;
  heading.textContent = title;
  body.textContent = description;
  panel.append(heading, body);
  return panel;
});
explanation.replaceChildren(...panels);
let step = 0;
function display(index) {
  step = index;
  dialog.dataset.step = index;
  panels.forEach((panel, i) => {
    panel.inert = i !== index;
  });
  dialog.setAttribute("aria-labelledby", "demo-title-" + index);
  dialog.querySelector(".sample span").textContent = index === 3 ? "Sunset.mp4" : "Sunset.mov";
  dialog.querySelector(".convert").textContent = index === 2 ? "Save MP4…" : "Convert to MP4";
  dialog.querySelector(".controls span").textContent = index + 1 + " of " + steps.length;
  dialog.querySelector(".back").disabled = index === 0;
  dialog.querySelector(".next").textContent = index === steps.length - 1 ? "Done" : "Next";
}
function next() {
  if (step < steps.length - 1) display(step + 1);
  else dialog.close();
}
document.querySelectorAll("[data-demo]").forEach((button) => {
  button.addEventListener("click", () => {
    display(0);
    dialog.showModal();
    dialog.querySelector(".next").focus({ preventScroll: true });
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
  if (event.key === "ArrowRight" && step < steps.length - 1) next();
  if (event.key === "ArrowLeft" && step > 0) display(step - 1);
});
const features = document.querySelectorAll(".options details");
const illustrations = document.querySelectorAll(".art");
features.forEach((item, index) => {
  item.addEventListener("toggle", () => {
    if (!item.open) return;
    illustrations.forEach((art, i) => (art.hidden = i !== index));
    if (location.hash !== "#" + item.id && (index > 0 || location.hash))
      history.replaceState(null, "", "#" + item.id);
  });
});
// Keep the open feature in the address so it can be shared and survives a refresh.
function openLinked() {
  const linked = [...features].find((item) => "#" + item.id === location.hash);
  if (linked) linked.open = true;
}
openLinked();
addEventListener("hashchange", openLinked);

// Keep a working, version-pinned download if GitHub is unavailable or rate-limits requests.
if (location.protocol === "https:") {
  fetch("https://api.github.com/repos/edgetr/Drop/releases/latest", { credentials: "omit" })
    .then((response) => (response.ok ? response.json() : null))
    .then((release) => {
      const dmg = release?.assets?.find((asset) => /^Drop-[\d.]+\.dmg$/.test(asset.name));
      if (dmg?.browser_download_url.startsWith("https://github.com/edgetr/Drop/releases/download/")) {
        document.querySelectorAll("a.primary").forEach((link) => (link.href = dmg.browser_download_url));
      }
    })
    .catch(() => {});
}
