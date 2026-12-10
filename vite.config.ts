import { defineConfig } from "vite";
import react from "@vitejs/plugin-react";
import tailwindcss from "@tailwindcss/vite";

export default defineConfig({
  plugins: [react(), tailwindcss()],
  base: process.env.VITE_BASE || "/",
  // Production serves same-origin assets without Vary: Origin. Matching that
  // here lets the offline precache satisfy later module requests in preview.
  preview: { cors: false },
  build: {
    target: "es2022",
    // bwip-js/browser is one 925 kB module (symbology data included) and cannot be split.
    chunkSizeWarningLimit: 1000,
    rollupOptions: {
      output: {
        manualChunks(id) {
          if (id.includes("node_modules/pdfjs-dist")) return "vendor-pdfjs";
          if (id.includes("node_modules/@cantoo/pdf-lib")) return "vendor-pdflib";
          if (id.includes("node_modules/@fontsource-variable")) return "fonts";
          if (id.includes("node_modules/react-dom") || id.includes("node_modules/react")) return "vendor-react";
        },
      },
    },
  },
});
