#!/usr/bin/env python3
"""Writes Sources/MyBusinessManagerCore/AssistantToolsData.swift from ai_tools.json (the web version's tool list:
name, description, parameters). A few descriptions are reworded for the Mac app. Run from the repository's top."""
import json, pathlib
here = pathlib.Path(__file__).parent
tools = json.load(open(here / 'ai_tools.json'))
REWORD = {
    'Settings → AI → Reindex': 'Settings → AI assistant → Build the Index',
    'Filter by ledger type_key (e.g. "income.sales", "expense.rent"). Omit to return all types.':
        'Filter by kind: "Income", "Expense" or "Capital Contribution". Omit to return all kinds.',
    'Ledger type key, e.g. "Income" or "Expense".': 'The kind: "Income", "Expense" or "Capital Contribution".',
    'one row per ledger type': 'one row per kind and category',
    'Returns one row per type': 'Returns one row per kind and category',
    '(Mozilla Readability extraction, same as Firefox Reader Mode)': '(the page without its menus, scripts and styling)',
    'PDF / DOCX / XLSX / CSV / TXT / MD': 'PDF / Word / XLSX / CSV / TXT / MD / HTML',
}
out = []
for t in tools:
    text = json.dumps({'name': t['name'], 'description': t['description'], 'parameters': t['parameters'],
                       'write': bool(t.get('write')), 'web': bool(t.get('web'))}, ensure_ascii=False)
    for a, b in REWORD.items():
        text = text.replace(json.dumps(a, ensure_ascii=False)[1:-1], json.dumps(b, ensure_ascii=False)[1:-1])
    out.append(text)
body = '[\n' + ',\n'.join(out) + '\n]'
assert '"""#' not in body
swift = '''// GENERATED from the web version's ai-tools.ts by scratch/registry/make_ai_tools.py (see Docs/Development.md):
// what the assistant may call, with the words that tell the model when to call each. Not written by hand; change
// the generator, not this file.
enum AssistantToolsData {
    static let json = #"""
''' + body + '''
"""#
}
'''
pathlib.Path('Sources/MyBusinessManagerCore/AssistantToolsData.swift').write_text(swift)
print(len(tools), 'tools')
