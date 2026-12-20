# Math fonts

This folder holds the 19 fonts that formulas are drawn with: the fonts of
[KaTeX](https://github.com/KaTeX/KaTeX), as shipped in the
`ratex-katex-fonts` crate (0.1.16) of [RaTeX](https://github.com/erweixin/RaTeX),
whose layout engine (`crates/sumi-math`) uses their metrics. They are under
the SIL Open Font License 1.1, see `OFL.txt`; the license must ship with
them.

The Swift package bundles this folder as a resource of `SumiCore`, and the
Android library (`android/sumi-compose`) packages the same folder as assets,
so both platforms draw with the same files. `KaTeX_Caligraphic-Bold.ttf` is
left out: the layout never uses it.
