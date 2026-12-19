const dialog = document.querySelector("dialog");
const steps = [
  [
    "Shake to open",
    "Start dragging a file in Finder. Shake the pointer from side to side to bring Drop to you. You can also press Control–Option–D.",
  ],
  [
    "Drop in a file",
    "Release the file over the shelf. Add more from other folders, or paste with Command–V.",
  ],
  [
    "Make a copy",
    "Choose Convert to MP4 for a MOV. Drop puts the new video next to the original, ready to use.",
  ],
  ["Drag it out", "Drag the MP4 to a folder or another app. You can also press Command–S to save a copy."],
];
let step = 0;
function display(index) {
  step = index;
  dialog.dataset.step = index;
  dialog.querySelector("h2").textContent = steps[index][0];
  dialog.querySelector("p").textContent = steps[index][1];
  dialog.querySelector(".sample span").textContent = index === 3 ? "Sunset.mp4" : "Sunset.mov";
  dialog.querySelector(".convert").textContent = index === 2 ? "Save MP4…" : "Convert to MP4";
  dialog.querySelector(".controls span").textContent = index + 1 + " / " + steps.length;
  dialog.querySelector(".back").disabled = index === 0;
  dialog.querySelector(".next").textContent = index === steps.length - 1 ? "Done" : "Next →";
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
  });
});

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
