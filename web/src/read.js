export async function extract(file) {
  if (file.size > 5 * 1024 * 1024) throw Error("Files must be under 5 MB.");
  const ext = file.name.split(".").pop().toLowerCase();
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
      "Choose PDF, DOCX, TXT, Markdown, CSV, Python, JSON or log files.",
    );
  text = text.trim();
  if (!text) throw Error("No text detected. Scanned pages need OCR first.");
  if (text.length > 16000)
    throw Error("Select a shorter excerpt, up to 16,000 characters.");
  return { name: file.name, text };
}
