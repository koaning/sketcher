# SwiftMath (vendored subset)

LaTeX typesetting for Sketcher's math layer. This is the `MathRender` part of
[mgriebling/SwiftMath](https://github.com/mgriebling/SwiftMath) 1.7.3
(commit `fa8244ed032f4a1ade4cb0571bf87d2f1a9fd2d7`), MIT licensed (see `LICENSE`).

Changes from upstream:

- Only the `MathRender` sources and the Latin Modern Math font (the default; GUST Font License) are included.
  The other `MTFontManager` fonts are not bundled, so don't call them.
- `MTFont.fontBundle` looks for `mathFonts.bundle` in the app's `Contents/Resources` before falling back to
  SwiftPM's `Bundle.module`. SwiftPM's accessor only checks the `.app` root, where code signing doesn't allow
  extra files, so the upstream package can't load its fonts from a signed `.app` built with `scripts/build-app.sh`.
