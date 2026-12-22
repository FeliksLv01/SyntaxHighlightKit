# Third-party materials

The compressed grammar tables in `Sources/NativeHighlight/Grammars` are derived from [highlight.js 11.13.0](https://github.com/highlightjs/highlight.js/tree/11.13.0). The scanner follows the upstream highlighting algorithm. Keep the upstream BSD 3-Clause [license](LICENSE) and [notice](NOTICE.txt) when redistributing these materials.

The two palettes use colors from [Base16 Default Light](https://github.com/highlightjs/highlight.js/blob/11.13.0/src/styles/base16/default-light.css) and [Base16 Default Dark](https://github.com/highlightjs/highlight.js/blob/11.13.0/src/styles/base16/default-dark.css) by Chris Kempson. The upstream CSS credits the base16-schemes-source collection under MIT or more permissive terms.

[HighlighterSwift 3.1.0](https://github.com/smittytone/HighlighterSwift/tree/3.1.0) is an optional benchmark dependency. Its [license](https://github.com/smittytone/HighlighterSwift/blob/3.1.0/LICENCE.md) covers the Swift wrapper and its bundled third-party materials. The SwiftPM library target does not link it. The npm packages and the upstream test inputs are development tools and are excluded from the distributed Swift target.

## MIT terms for the Base16 palette

Copyright (c) Chris Kempson

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
