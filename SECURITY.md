# Security policy

## Supported versions

The latest commit on `main` is supported.

## Privacy model

ToolKit has no server component. Files are read by the browser tab and processed in memory or in a Web Worker. The service worker caches same-origin static assets only. IndexedDB stores preferences and optional local metadata; file contents are never stored unless the user enables "Keep copies of recent files".

The HTTP Client tool generates request code. It does not send a request. This keeps the no-upload guarantee absolute.

## Reporting a vulnerability

Open a private security advisory on this repository. Include:

- The affected route or tool.
- Steps to reproduce.
- The browser and version.
- The expected result and the observed result.

Do not attach private files to an issue. Do not open a public issue for a security problem.

We aim to acknowledge a report within seven days and ship a fix or a documented mitigation within 30 days when the issue is confirmed.
