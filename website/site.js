const dialog = document.querySelector("dialog");
const steps = [
  ["Bring up Drop", "Open Drop from Applications. To bring it back, click the stack in the menu bar or shake a file as you drag it."],
  ["Add the video", "Release the file over Drop. You can add more files from other folders."],
  ["Convert to MP4", "Click Convert to MP4. Drop selects the new copy and keeps your MOV unchanged."],
  ["Save the copy", "Drag the MP4 into a folder or click Save MP4 and choose where to save it."],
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
  if (event.altKey || event.ctrlKey || event.metaKey || event.shiftKey) return;
  if (event.key === "ArrowRight" && step < steps.length - 1) next();
  if (event.key === "ArrowLeft" && step > 0) display(step - 1);
});
const features = [...document.querySelectorAll(".options details")];
const illustrations = document.querySelectorAll(".art");
// A switch can fire two toggle events. Read the final group state on either one.
function syncFeature() {
  const index = features.findIndex((item) => item.open);
  illustrations.forEach((art, i) => (art.hidden = i !== Math.max(0, index)));
  const hash = index === -1 ? "#features" : "#" + features[index].id;
  if (index === 0 && (!location.hash || location.hash === "#top")) return;
  if (location.hash !== hash) history.replaceState(null, "", hash);
}
function openLinked() {
  const linked = features.find((item) => "#" + item.id === location.hash);
  if (linked) {
    linked.open = true;
    // Expanding a row changes the position of the fragment target.
    linked.scrollIntoView({ behavior: "instant" });
  } else if (location.hash === "#features") {
    features.forEach((item) => (item.open = false));
    document.getElementById("features").scrollIntoView({ behavior: "instant" });
  }
}
features.forEach((item) => item.addEventListener("toggle", syncFeature));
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
