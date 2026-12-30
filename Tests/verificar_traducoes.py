#!/usr/bin/env python3
"""Verifica os catálogos de traduções (String Catalogs) do Portugal Towers para iOS.

Corre sem Xcode nem Mac (só Python 3):

    python3 Tests/verificar_traducoes.py            # verificação completa
    python3 Tests/verificar_traducoes.py --listar   # lista os textos do código e o catálogo de cada um

Falha (código 1) quando:
  * um catálogo não é JSON válido, não é UTF-8, não está em NFC ou tem chaves repetidas;
  * falta uma das oito línguas obrigatórias (en-GB, zh-Hans, hi, es, ar, fr-FR, bn, pt-PT) numa chave, ou uma tradução está vazia
    ou num estado diferente de "translated" (o Xcode marca assim as chaves novas que encontra ao compilar);
  * os marcadores (%@, %lld, %1$@…) de uma tradução não correspondem aos da chave;
  * um plural não tem as categorias exigidas pela língua (CLDR);
  * um texto do código que parece visível para o utilizador não está no catálogo do seu alvo
    nem na lista de exceções Tests/traducoes-excecoes.txt.

Chaves do catálogo que já não aparecem no código só dão aviso.
"""
from __future__ import annotations

import io
import json
import re
import sys
import unicodedata
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
# As oito línguas mais faladas (falantes nativos e não nativos): inglês, chinês mandarim, hindi,
# espanhol, árabe, francês, bengali e português. en-GB é a língua de base e de recurso.
LANGUAGES = ("en-GB", "zh-Hans", "hi", "es", "ar", "fr-FR", "bn", "pt-PT")
# Categorias de plural do CLDR que cada língua usa com números inteiros.
PLURAL_CATEGORIES = {
    "en-GB": {"one", "other"}, "zh-Hans": {"other"}, "hi": {"one", "other"}, "es": {"one", "many", "other"},
    "ar": {"zero", "one", "two", "few", "many", "other"}, "fr-FR": {"one", "many", "other"}, "bn": {"one", "other"},
    "pt-PT": {"one", "many", "other"},
}

APP = ROOT / "PortugalTowers" / "Localizable.xcstrings"
WIDGETS = ROOT / "PortugalTowersWidgets" / "Localizable.xcstrings"
INFOPLIST = ROOT / "PortugalTowers" / "InfoPlist.xcstrings"
INFOPLIST_KEYS = {"CFBundleDisplayName", "NSCameraUsageDescription", "NSLocationWhenInUseUsageDescription",
                  "NSPhotoLibraryAddUsageDescription"}
EXCEPTIONS = ROOT / "Tests" / "traducoes-excecoes.txt"

# Pasta do código → catálogos onde os seus textos têm de estar.
SOURCES = {
    "PortugalTowers": [APP],
    "PortugalTowersWidgets": [WIDGETS],
    "WidgetShared": [APP, WIDGETS],  # compilado nos dois alvos
}

# Texto imediatamente antes de um literal que mostra que não é para o utilizador.
TECHNICAL_CONTEXT = re.compile(
    r"(verbatim:|forKey:|systemImage:|systemName:|Image\(|Logger\(|subsystem:|category:|\blog\.\w+\(|"
    r"\.(notice|error|debug|info|warning|fault)\(|URL\(string:|forInfoDictionaryKey:|forHTTPHeaderField:|"
    r"URLQueryItem\(|\bname:|identifier:|precondition\w*\(|DispatchQueue\(label:|appending\(path:|"
    r"\bpath:|\bhost:|\bget\(|forSecurityApplicationGroupIdentifier:|httpMethod =|setValue\(|"
    r"Data\(|\.contains\(|hasPrefix\(|hasSuffix\(|separator:|of:|with:|\bcase |\bkind\b|AppStorage\(|"
    r"accessibilityIdentifier\(|value\(\"|\.value\(|\"\w+\": |Color\(|logoName)\s*$"
)
# Literais que nunca são texto: identificadores, símbolos SF, URLs, formatos, cabeçalhos HTTP.
TECHNICAL_LITERAL = re.compile(
    r"^([a-z0-9_]+|[A-Za-z0-9_\-]*[._/:][A-Za-z0-9_.\-/:]*|https?://.*|%[0-9.]*[a-z]+|[\W\d_]*|"
    r"[A-Z0-9]{1,5}( [A-Z0-9]{1,5})?)$|\r|^[A-Za-z\-]+: "
)
# Ficheiros de dados (topónimos, servidores): só contam os literais em contexto de tradução.
DATA_FILES = {"NUTS3.swift", "SpeedTestServers.swift", "Operator.swift", "RadioStatus.swift"}
# Contextos que pedem sempre tradução, seja qual for a forma do literal.
LOCALIZABLE_CONTEXT = re.compile(
    r"(\bText\(|Label\(|Button\(|Toggle\(|Section\(|Picker\(|NavigationLink\(|\bTab\(|Menu\(|"
    r"ContentUnavailableView\(|LabeledContent\(|TextField\(|prompt: Text\(|navigationTitle\(|"
    r"accessibility(Label|Hint|Value)\(|confirmationDialog\(|\.alert\(|configurationDisplayName\(|"
    r"\.description\(|IntentDescription\(|String\(localized: |LocalizedStringResource = |title: )$"
)

SPECIFIER = re.compile(r"%(?:(\d+)\$)?(?:ll|l|h)?([@dDuUxXoOfeEgGcCsSpaA])|%%")


def nfc(text: str) -> str:
    return unicodedata.normalize("NFC", text)


def specifiers(text: str) -> list[str]:
    """Tipos dos marcadores, pela ordem dos argumentos (os posicionais %2$@ são reordenados)."""
    found = []
    sequential = 0
    for match in SPECIFIER.finditer(text):
        if match.group(0) == "%%":
            continue
        position, kind = match.group(1), match.group(2)
        kind = {"d": "i", "D": "i", "u": "i", "U": "i", "x": "i", "X": "i", "o": "i", "O": "i",
                "f": "f", "e": "f", "E": "f", "g": "f", "G": "f", "a": "f", "A": "f"}.get(kind, kind)
        if position:
            index = int(position) - 1
        else:
            index = sequential
            sequential += 1
        found.append((index, kind))
    return [kind for _, kind in sorted(found)]


def generic(key: str) -> str:
    """A chave com os marcadores trocados por ¤, para comparar com o código."""
    return SPECIFIER.sub(lambda m: "%" if m.group(0) == "%%" else "¤", key)


# ---------------------------------------------------------------- leitura do Swift

def swift_literals(source: str):
    """Devolve (linha, contexto antes do literal, texto com \\(…) trocado por ¤, número de interpolações)."""
    i, n, line = 0, len(source), 1
    while i < n:
        c = source[i]
        if c == "\n":
            line += 1
            i += 1
        elif source.startswith("//", i):
            while i < n and source[i] != "\n":
                i += 1
        elif source.startswith("/*", i):
            end = source.find("*/", i + 2)
            line += source.count("\n", i, end)
            i = end + 2
        elif c == '"' or (c == "#" and source.startswith('#"', i)):
            raw = c == "#"
            if raw:
                i += 1
            multiline = source.startswith('"""', i)
            delimiter = '"""' if multiline else '"'
            start_line = line
            context = source[source.rfind("\n", 0, i) + 1:i]
            i += len(delimiter)
            text, interpolations = [], 0
            while i < n:
                if source.startswith(delimiter + ("#" if raw else ""), i):
                    i += len(delimiter) + (1 if raw else 0)
                    break
                ch = source[i]
                if ch == "\\" and not raw:
                    nxt = source[i + 1]
                    if nxt == "(":
                        depth, j = 1, i + 2
                        while depth:
                            if source[j] == "(":
                                depth += 1
                            elif source[j] == ")":
                                depth -= 1
                            elif source[j] == '"':
                                j = source.index('"', j + 1)
                            j += 1
                        text.append("\u0000")
                        interpolations += 1
                        i = j
                        continue
                    if nxt == "\n":  # continuação de linha num literal multilinha
                        text.append("\u0001\n")
                        i += 2
                        line += 1
                        continue
                    text.append({"n": "\n", "r": "\r", "t": "\t", '"': '"', "\\": "\\", "0": "\0"}.get(nxt, nxt))
                    i += 2
                    continue
                if ch == "\n":
                    line += 1
                text.append(ch)
                i += 1
            value = "".join(text)
            if multiline:
                lines = value.split("\n")[1:-1]
                indent = min((len(l) - len(l.lstrip()) for l in lines if l.strip()), default=0)
                value = "\n".join(l[indent:] for l in lines).replace("\u0001\n", "")
            yield start_line, context, value, interpolations
        else:
            i += 1


def code_texts():
    for folder, catalogs in SOURCES.items():
        for path in sorted((ROOT / folder).rglob("*.swift")):
            source = path.read_text(encoding="utf-8")
            for line, context, value, interpolations in swift_literals(source):
                if not re.search(r"[A-Za-zÀ-ÿ]", value) or context.endswith("comment: "):
                    continue
                if not LOCALIZABLE_CONTEXT.search(context) and (
                        path.name in DATA_FILES or TECHNICAL_LITERAL.search(value) or TECHNICAL_CONTEXT.search(context)):
                    continue
                key = value.replace("%", "%%") if interpolations else value
                key = nfc(key.replace("\u0000", "¤"))
                yield path.relative_to(ROOT).as_posix(), line, key, catalogs


# ---------------------------------------------------------------- catálogos

class Problems:
    def __init__(self):
        self.errors: list[str] = []
        self.warnings: list[str] = []

    def error(self, text):
        self.errors.append(text)

    def warn(self, text):
        self.warnings.append(text)


def load_catalog(path: Path, problems: Problems) -> dict:
    raw = path.read_bytes()
    try:
        text = raw.decode("utf-8")
    except UnicodeDecodeError as exc:
        problems.error(f"{path.name}: não é UTF-8 ({exc})")
        return {}
    if text.startswith("\ufeff"):
        problems.error(f"{path.name}: tem BOM")
    if nfc(text) != text:
        problems.error(f"{path.relative_to(ROOT)}: há texto que não está em NFC (acentos decompostos)")

    def no_duplicates(pairs):
        seen = {}
        for key, value in pairs:
            if key in seen:
                problems.error(f"{path.relative_to(ROOT)}: chave repetida {key!r}")
            seen[key] = value
        return seen

    try:
        catalog = json.loads(text, object_pairs_hook=no_duplicates)
    except json.JSONDecodeError as exc:
        problems.error(f"{path.relative_to(ROOT)}: JSON inválido ({exc})")
        return {}
    if catalog.get("sourceLanguage") != "en-GB":
        problems.error(f"{path.relative_to(ROOT)}: sourceLanguage deve ser en-GB")
    return catalog.get("strings", {})


def check_unit(where: str, unit: dict, expected: list[str], problems: Problems):
    if not isinstance(unit, dict) or unit.get("state") != "translated":
        problems.error(f"{where}: estado {unit.get('state') if isinstance(unit, dict) else None!r}, esperado 'translated'")
        return
    value = unit.get("value", "")
    if not value.strip():
        problems.error(f"{where}: tradução vazia")
    if specifiers(value) != expected:
        problems.error(f"{where}: marcadores {specifiers(value)} não correspondem a {expected}: {value!r}")
    if "%" in SPECIFIER.sub("", value):
        problems.error(f"{where}: '%' solto (escreve %% para um sinal de percentagem): {value!r}")


def check_entry(catalog_name: str, key: str, entry: dict, problems: Problems):
    if entry.get("shouldTranslate") is False:
        return
    expected = specifiers(key) if catalog_name != INFOPLIST.name else []
    localizations = entry.get("localizations", {})
    for language in LANGUAGES:
        where = f"{catalog_name} [{language}] {key!r}"
        localization = localizations.get(language)
        if not localization:
            problems.error(f"{where}: falta a tradução")
            continue
        if "stringUnit" in localization:
            check_unit(where, localization["stringUnit"], expected, problems)
        elif "variations" in localization:
            plural = localization["variations"].get("plural")
            if not plural:
                problems.error(f"{where}: só são suportadas variações de plural")
                continue
            missing = PLURAL_CATEGORIES[language] - plural.keys()
            if missing:
                problems.error(f"{where}: faltam as categorias de plural {sorted(missing)}")
            for category, variant in plural.items():
                check_unit(f"{where} ({category})", variant.get("stringUnit"), expected, problems)
        elif "substitutions" in localization:
            problems.error(f"{where}: substituições não são verificadas por este script")
        else:
            problems.error(f"{where}: localização sem valor")


def main() -> int:
    problems = Problems()
    exceptions = set()
    if EXCEPTIONS.exists():
        for line in EXCEPTIONS.read_text(encoding="utf-8").splitlines():
            if line.strip() and not line.startswith("#"):
                exceptions.add(nfc(line.rstrip("\n")))

    catalogs = {path: load_catalog(path, problems) for path in (APP, WIDGETS, INFOPLIST)}
    for path, strings in catalogs.items():
        for key, entry in strings.items():
            check_entry(path.name, key, entry, problems)
    missing_plist = INFOPLIST_KEYS - catalogs[INFOPLIST].keys()
    if missing_plist:
        problems.error(f"InfoPlist.xcstrings: faltam {sorted(missing_plist)}")

    generic_keys = {path: {} for path in catalogs}
    for path, strings in catalogs.items():
        for k in strings:
            generic_keys[path].setdefault(generic(k), []).append(k)
    used = {path: set() for path in catalogs}
    listing = "--listar" in sys.argv
    for file, line, key, targets in code_texts():
        if key in exceptions:
            continue
        found = []
        for catalog in targets:
            match = generic_keys[catalog].get(generic(key))
            if match:
                used[catalog].update(match)  # o mesmo texto pode ter marcadores de tipos diferentes
                found.append(catalog.parent.name)
            else:
                problems.error(f"{file}:{line}: texto sem entrada em {catalog.parent.name}/Localizable.xcstrings: {key!r}")
        if listing:
            print(f"{file}:{line}\t{'+'.join(found) or '—'}\t{key}")

    for catalog in (APP, WIDGETS):
        for key in sorted(set(catalogs[catalog]) - used[catalog]):
            problems.warn(f"{catalog.parent.name}/Localizable.xcstrings: chave sem uso aparente no código: {key!r}")

    for warning in problems.warnings:
        print(f"aviso: {warning}")
    for error in problems.errors:
        print(f"ERRO: {error}")
    counts = ", ".join(f"{p.parent.name}/{p.name}: {len(s)}" for p, s in catalogs.items())
    if problems.errors:
        print(f"FALHOU — {len(problems.errors)} erro(s). Chaves: {counts}")
        return 1
    print(f"OK — traduções completas em {', '.join(LANGUAGES)}. Chaves: {counts}")
    return 0


if __name__ == "__main__":
    sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding="utf-8")
    sys.exit(main())
