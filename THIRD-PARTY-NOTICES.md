# Third-party notices

Harf for Mac includes the following for dictation. Harf itself is licensed under the GNU General Public License v3.0 or later (see LICENSE).

## tinyasr

Speech recognition library and models (`uz.tzf`, `en-ru-uk.tzf`), and its spoken language identification model tinylid (`tinylid.bin`), built from commit `fcb04d3b46fde69a6f73461a75567f94d613f0f9` of https://github.com/dkaraush/tinyasr.
License: GNU General Public License v3.0 or later, the same text as LICENSE.
The Uzbek model was trained in collaboration with kotib.ai (https://kotib.ai/).

The models were trained mainly on YODAS v3 (ESPnet, https://huggingface.co/datasets/espnet/yodas3), a corpus of Creative Commons-licensed YouTube audio, under CC BY 3.0 (https://creativecommons.org/licenses/by/3.0/). See the dataset card for per-source attribution.

## Silero VAD

Voice activity detection model (`silero_vad.onnx`), distributed with tinyasr. From https://github.com/snakers4/silero-vad.

MIT License

Copyright (c) 2020-present Silero Team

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
