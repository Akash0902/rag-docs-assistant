async function picture(file) {
  let bitmap;
  try {
    bitmap = await createImageBitmap(file);
  } catch {
    throw Error("Cannot decode this picture. Try a PNG or JPG.");
  }
  try {
    const { width, height } = bitmap;
    if (width * height > 32000000)
      throw Error("Crop the image to under 32 megapixels.");
    const scale = Math.min(1, 2048 / Math.max(width, height));
    const canvas = document.createElement("canvas");
    canvas.width = Math.max(1, Math.round(width * scale));
    canvas.height = Math.max(1, Math.round(height * scale));
    const ctx = canvas.getContext("2d");
    ctx.fillStyle = "#fff";
    ctx.fillRect(0, 0, canvas.width, canvas.height);
    ctx.drawImage(bitmap, 0, 0, canvas.width, canvas.height);
    for (const quality of [0.93, 0.83, 0.7]) {
      const image = canvas.toDataURL("image/jpeg", quality);
      if (
        image.startsWith("data:image/jpeg;base64,") &&
        image.length <= 3000000
      )
        return { name: file.name || "screenshot.jpg", image };
    }
    throw Error("Crop the image and try again.");
  } finally {
    bitmap.close();
  }
}

export async function extract(file) {
  if (file.size > 5 * 1024 * 1024) throw Error("Files must be under 5 MB.");
  const ext = file.name.split(".").pop().toLowerCase();
  if (
    ["png", "jpg", "jpeg", "webp"].includes(ext) ||
    ["image/jpeg", "image/png", "image/webp"].includes(file.type)
  )
    return picture(file);
  let text = "";
  if (ext === "pdf") {
    const pdf = await import("pdfjs-dist");
    pdf.GlobalWorkerOptions.workerSrc = (
      await import("pdfjs-dist/build/pdf.worker.min.mjs?url")
    ).default;
    const task = pdf.getDocument({
      data: new Uint8Array(await file.arrayBuffer()),
      isEvalSupported: false,
    });
    try {
      const doc = await task.promise;
      for (
        let n = 1;
        n <= Math.min(doc.numPages, 60) && text.length <= 16000;
        n++
      ) {
        const page = await doc.getPage(n);
        text +=
          (await page.getTextContent()).items.map((t) => t.str).join(" ") +
          "\n";
      }
      if (doc.numPages > 60) throw Error("Use a PDF with up to 60 pages.");
    } finally {
      await task.destroy();
    }
  } else if (ext === "docx") {
    const { unzipSync, strFromU8 } = await import("fflate");
    const data = unzipSync(new Uint8Array(await file.arrayBuffer()), {
      filter: (f) => f.name === "word/document.xml" && f.originalSize < 4000000,
    });
    if (!data["word/document.xml"])
      throw Error("Cannot read this document. Export it as plain text.");
    const doc = new DOMParser().parseFromString(
      strFromU8(data["word/document.xml"]),
      "application/xml",
    );
    text = [...doc.getElementsByTagName("w:p")]
      .map((p) => p.textContent)
      .join("\n");
  } else if (["txt", "md", "csv", "py", "json", "log"].includes(ext))
    text = await file.text();
  else
    throw Error(
      "Choose PNG, JPG, WebP, PDF, DOCX, TXT, Markdown, CSV, Python, JSON or log files.",
    );
  text = text.trim();
  if (!text) throw Error("No text detected. Scanned pages need OCR first.");
  if (text.length > 16000)
    throw Error("Select a shorter excerpt, up to 16,000 characters.");
  return { name: file.name, text };
}
