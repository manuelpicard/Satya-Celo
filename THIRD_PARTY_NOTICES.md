# Third-party material

The MIT license in [`LICENSE`](LICENSE) covers the code and the documentation written for this project. It does not cover the files listed here. They belong to others and keep their own licenses.

Adobe, C2PA, OpenAI, Google, Celo and Self are not involved in this project and do not endorse it.

## Test photo "A" (CC BY-SA 4.0)

- **Creator:** Adobe, as named by the source collection
- **Source:** [`legacy/1.4/image/jpeg/adobe-20220124-A.jpg`](https://github.com/c2pa-org/public-testfiles/blob/22beccc075707475b038d8789d0136c009e43143/legacy/1.4/image/jpeg/adobe-20220124-A.jpg) in the C2PA public test files
- **License:** [Creative Commons Attribution-ShareAlike 4.0 International](https://creativecommons.org/licenses/by-sa/4.0/), provided without warranties as described there

The files below are adapted from it. They stay under CC BY-SA 4.0, also after our changes.

| File | What we changed |
|---|---|
| `satya/demo/corpus_src/foto_A.jpg` | Removed all metadata except the color profile. The picture itself is unchanged. |
| `satya/demo/corpus/07_foto_unsigniert.jpg` | Same file as above. |
| `satya/demo/corpus/06_foto_kamera_signiert.jpg` | Metadata removed, then signed with the demo certificate of this repository. No real camera signed this photo. |
| `satya/demo/corpus/08_foto_gefaelschte_ki_signatur.jpg` | Metadata removed, then signed with a self-made certificate that carries the name "OpenAI OpCo, LLC". This is a deliberate forgery for testing. It does not come from OpenAI, and Satya must reject it. |
| `satya/demo/corpus/10_foto_gefaelschte_sd_parameter.png` | Converted to PNG, with made-up Stable Diffusion parameters added for testing. |
| `satya/demo/corpus/11_foto_mensch_bezeugt.jpg` | Cropped to 800 × 600 pixels and saved again as JPEG. |

## Test photo "XCA" (MIT)

- **Creator:** Adobe
- **Source:** [`sdk/tests/fixtures/XCA.jpg`](https://github.com/contentauth/c2pa-rs/blob/a55312027c089b961e05f3630a6bb9048d55489c/sdk/tests/fixtures/XCA.jpg) in `contentauth/c2pa-rs`
- **License:** MIT or Apache-2.0, used here under MIT (text below)

| File | What we changed |
|---|---|
| `satya/demo/corpus_src/foto_XCA.jpg` | Nothing. |
| `satya/demo/corpus/09_foto_mit_sd_wasserzeichen.png` | Converted to PNG, with the public Stable Diffusion XL watermark embedded for testing. |

```text
MIT License

© Copyright 2020 Adobe. All rights reserved.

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
```

## C2PA trust lists (CC BY 4.0)

- **Files:** `satya/satya/trust/C2PA-TRUST-LIST.pem` and `satya/satya/trust/C2PA-TSA-TRUST-LIST.pem`
- **Creator:** Coalition for Content Provenance and Authenticity (C2PA)
- **Source:** [`trust-list/`](https://github.com/c2pa-org/conformance-public/tree/main/trust-list) in `c2pa-org/conformance-public`, version of 13 August 2026, unchanged
- **License:** [Creative Commons Attribution 4.0 International](https://creativecommons.org/licenses/by/4.0/)

## Interim trust list (not used)

`satya/satya/trust/ITL-allowed.sha256.txt`, `ITL-anchors.pem` and `ITL-store.cfg` are a copy of the frozen interim list from [contentcredentials.org](https://contentcredentials.org/verify). The official C2PA lists above have replaced it, and no code in this repository reads these files. They state no license of their own.

## Bundled Solidity libraries

| Library | Folder | License |
|---|---|---|
| OpenZeppelin Contracts 5.7.0 | `satya-agent/contracts/lib/openzeppelin-contracts` | [MIT](satya-agent/contracts/lib/openzeppelin-contracts/LICENSE) |
| Forge Standard Library 1.17.0 | `satya-agent/contracts/lib/forge-std` | [MIT](satya-agent/contracts/lib/forge-std/LICENSE-MIT) or [Apache-2.0](satya-agent/contracts/lib/forge-std/LICENSE-APACHE) |
| Semaphore contracts 4.14.5 (unchanged, contract files only) | `satya-agent/contracts/lib/semaphore` | [MIT](satya-agent/contracts/lib/semaphore/LICENSE) |
| zk-kit LeanIMT 2.0.1 (unchanged, contract files only) | `satya-agent/contracts/lib/zk-kit-lean-imt` | [MIT](satya-agent/contracts/lib/zk-kit-lean-imt/LICENSE) |
| [poseidon-solidity](https://github.com/chancehudson/poseidon-solidity) 0.0.5 by Chance Hudson (unchanged, one file) | `satya-agent/contracts/lib/poseidon-solidity` | MIT, as stated in the file and in its npm package |

Python and npm packages are not part of this repository. They are installed from their registries under their own licenses.

## AI-generated test material

We claim no rights in these files. The signatures inside the original images come from OpenAI and Google. They are kept because the tests check them.

- **OpenAI gpt-image:** `satya/demo/samples/ki_gpt_image.png`, `satya-agent/public/demo/ki_gpt_image.png` and the corpus files `01` and `03`
- **Google Nano Banana 2:** `satya/demo/samples/ki_nano_banana.png` and the corpus files `02`, `04` and `05`
- **OpenAI gpt-5-mini:** the texts `satya/demo/corpus_src/ki_text_*.txt` and the corpus files `16` to `22`

## Public-domain texts

The corpus files `12` to `15` quote Franz Kafka (*Die Verwandlung*), Johann Wolfgang von Goethe (*Faust I*) and the Brothers Grimm (*Rotkäppchen*). Their copyright has expired. In file `13` one word is changed on purpose.
