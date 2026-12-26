"""Write training text for words.bin: runs of Thai, Lao, Khmer and Burmese letters
with a | wherever ICU breaks lines. See THIRD_PARTY.md for the sources."""

import hashlib
import random
import re
import sys
import zipfile
from collections import Counter
from pathlib import Path

import icu

if icu.ICU_VERSION != '76.1':
    raise ValueError(f'Expected ICU 76.1, not {icu.ICU_VERSION}')
sources = Path(sys.argv[1])
corpus = 'ALT-Parallel-Corpus-20191206'
sums = {
    corpus + '.zip': '05f7b31b517d4c4e074bb7fb57277758c0e3e15d1ad9cfc5727e9bce79b07bbd',
    'thaidict.txt': '3166abde40c0f44ab91c28f5ce96d7d1472cb7882e1c0bda0a72f8f69dba4274',
    'laodict.txt': '3c876934a3fa81031d2333525eafaca6a7c9f842e3b98f18c38880420afb5d36',
    'khmerdict.txt': '87bee2d17cd5148aa36957eb05409eefc124de8ad519b81b789298ef3e60b5d9',
    'burmesedict.txt': '61d8abc3d9102b2f9bf0c9f44db0d7ab89b18172d8cd26832e4c83174bd8673b',
    'common-voice-th.txt': '9fbd58d33edd6da3ccf631b21fe6d7a48b1d7c8bfab5b0acdfbac9f0ab7b01ab',
    'common-voice-lo.txt': 'c54de32744d3c7daf403f8ed18596233cc3e8edf453388a3a85842fc11816ee7',
    'common-voice-km.txt': '00442b9c1f69f11ef3cecd891c2cc8a0fb76b5389af062c9f342427bbc39bebd',
    'common-voice-my.txt': 'b0b63afa18a21f7f6a46ab713b9906bfdb959b431a0483cb7c2318cd63d1e5e9',
}
# Must hold the same letters as Letter.of() in words.zig.
languages = {
    'th': ('thai', 'th', '\u0e01-\u0e3a\u0e40-\u0e4e'),
    'lo': ('lao', 'lo', '\u0e81-\u0ebd\u0ec0-\u0ece\u0edc-\u0edf'),
    'km': ('khmer', 'khm', '\u1780-\u17d3\u17d7\u17dc\u17dd'),
    'my': ('burmese', 'my', '\u1000-\u103f'),
}
# The last sentences of the corpus stay out, to measure with.
sentences = 16_000
# Texts of dictionary words, so that the model has seen rare words too.
made_up = 20_000


def read(name):
    data = (sources / name).read_bytes()
    if hashlib.sha256(data).hexdigest() != sums[name]:
        raise ValueError(f'Unexpected contents in {name}')
    return data.decode('utf-8-sig')


def corpus_text(code):
    path = sources / (corpus + '.zip')
    if hashlib.sha256(path.read_bytes()).hexdigest() != sums[path.name]:
        raise ValueError(f'Unexpected contents in {path.name}')
    with zipfile.ZipFile(path) as archive:
        lines = archive.read(f'{corpus}/data_{code}.txt').decode('utf8').split('\n')
    return [line.partition('\t')[2] for line in lines if '\t' in line][:sentences]


for language, (name, code, letters) in languages.items():
    breaker = icu.BreakIterator.createLineInstance(icu.Locale(language))
    letters = re.compile(f'[{letters}]+')

    def words(run):
        breaker.setText(run)
        ends = [0, *breaker]
        return [run[a:b] for a, b in zip(ends, ends[1:])]

    lines = corpus_text(code) + read(f'common-voice-{language}.txt').split('\n')
    runs = [words(run) for line in lines for run in letters.findall(line)]
    used = Counter(word for run in runs for word in run)
    entries = (line.strip().split('\t')[0] for line in read(name + 'dict.txt').split('\n'))
    known = sorted({entry for entry in entries if letters.fullmatch(entry)})
    choose = random.Random(5)
    for _ in range(made_up):
        common = choose.choices(list(used), list(used.values()), k=4)
        rare = choose.choices(known, k=4)
        runs.append(words(''.join(a + b for a, b in zip(common, rare))))
    for run in runs:
        print('|'.join(run))
