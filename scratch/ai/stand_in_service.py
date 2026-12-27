#!/usr/bin/env python3
"""A stand-in AI service for looking at the assistant's window: it answers on this Mac only, calls one tool, then
gives a canned answer. Nothing real is asked anywhere."""
import json, sys
from http.server import BaseHTTPRequestHandler, HTTPServer

LOG = sys.argv[2] if len(sys.argv) > 2 else None

def reply(message):
    return {"id": "x", "object": "chat.completion", "choices": [{"index": 0, "message": message, "finish_reason": "stop"}]}

class H(BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def send(self, body, status=200):
        data = json.dumps(body).encode()
        self.send_response(status); self.send_header("Content-Type", "application/json"); self.send_header("Content-Length", str(len(data))); self.end_headers(); self.wfile.write(data)
    def do_GET(self):
        if self.path.endswith("/models"): return self.send({"data": [{"id": "stand-in-small"}, {"id": "stand-in-large"}]})
        self.send({"error": {"message": "not found"}}, 404)
    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers.get("Content-Length", "0"))) or b"{}")
        if LOG:
            with open(LOG, "a") as f: f.write(json.dumps({"path": self.path, "auth": self.headers.get("Authorization"), "body": body}) + "\n")
        if self.path.endswith("/embeddings"):
            return self.send({"data": [{"index": i, "embedding": [float(len(t) % 7), 1.0, float(t.lower().count("lease"))]} for i, t in enumerate(body.get("input", []))]})
        msgs = body.get("messages", [])
        last = msgs[-1] if msgs else {}
        text = (last.get("content") or "")
        if msgs and msgs[0].get("role") == "system" and "copy-editor" in (msgs[0].get("content") or ""):
            return self.send(reply({"role": "assistant", "content": text.replace("teh", "the").replace("  ", " ").strip() + "\n\n(Polished by the stand-in.)"}))
        if last.get("role") == "tool":
            names = [c["function"]["name"] for m in msgs if m.get("tool_calls") for c in m["tool_calls"]]
            asked = next((m.get("content") or "" for m in reversed(msgs) if m.get("role") == "user"), "").lower()
            if names and names[-1] == "read_created_document":
                # it read back the file it made: the same rows again with one more column, as a new file
                back = json.loads(last.get("content") or "{}")
                if back.get("error"): return self.send(reply({"role": "assistant", "content": "The file could not be read back: " + str(back.get("error"))}))
                rows = [json.loads(line) for line in (back.get("text") or "").split("\n") if line.startswith("[")]
                rows = [row + (["Month"] if i == 0 else [str(row[0])[:7]]) for i, row in enumerate(rows)]
                call = {"id": "call_6", "type": "function", "function": {"name": "create_document", "arguments": json.dumps({"title": back.get("title") or "Changed", "format": back.get("format") or "xlsx", "rows": rows})}}
                return self.send(reply({"role": "assistant", "content": None, "tool_calls": [call]}))
            if "then add" in asked and names == ["create_document"] and json.loads(last.get("content") or "{}").get("created"):
                # "make a spreadsheet … and then add a column": reads the file it has just made, by its name
                call = {"id": "call_5", "type": "function", "function": {"name": "read_created_document", "arguments": json.dumps({"file_name": json.loads(last.get("content")).get("file_name")})}}
                return self.send(reply({"role": "assistant", "content": None, "tool_calls": [call]}))
            if "create_document" in names:
                made = json.loads(last.get("content") or "{}")
                if made.get("created"):
                    # (the folder the result names: Downloads, or the one chosen in Settings)
                    folder = made.get("folder") or "Downloads"
                    place = "Downloads folder" if folder == "Downloads" else f'folder "{folder}"'
                    return self.send(reply({"role": "assistant", "content": f"**{made.get('file_name')}** is in your {place}. Use **Preview** below to look at it."}))
                return self.send(reply({"role": "assistant", "content": "The document could not be made: " + str(made.get("error"))}))
            if "propose_add_transaction" in names:
                return self.send(reply({"role": "assistant", "content": "I have staged that expense. It is waiting for your approval below."}))
            data = json.loads(last.get("content") or "{}")
            answer = ("Here is this year so far:\n\n| | Amount |\n|---|---|\n"
                      f"| Income | ${data.get('income_dollars', 0):,.2f} |\n| Expenses | ${data.get('expenses_dollars', 0):,.2f} |\n| **Net** | **${data.get('net_dollars', 0):,.2f}** |\n\n"
                      "1. Income is only what counts as income.\n2. An owner's money put in is left out.\n\n"
                      "The transactions are in [Finances → Ledger](mbm-nav:/ledger), and the charts in [Finances → Reports](mbm-nav:/reports).")
            return self.send(reply({"role": "assistant", "content": answer}))
        if "tools" not in body:
            return self.send(reply({"role": "assistant", "content": "OK"}))
        if text.startswith("[CHECK BY THE APP]") or "pretend" in text.lower():
            # an answer that claims a file it never made: for looking at the app's own note under it
            return self.send(reply({"role": "assistant", "content": "I've created the PDF and saved it to your Downloads folder."}))
        if "spreadsheet" in text.lower() or "excel" in text.lower() or "csv" in text.lower():
            # a spreadsheet: rows, the first one the headings; amounts as numbers, one as text with a $ to see it read
            rows = [["Date", "Payee", "Category", "Amount", "Receipt"],
                    ["2026-01-14", "Office Depot", "Supplies", 412.10, "Yes"],
                    ["2026-02-02", "Harbor Lane Properties", "Rent", 1850, "Yes"],
                    ["2026-02-19", "US Postal Service", "Postage", 96, "No"],
                    ["2026-03-04", "Brightline Insurance, Inc.", "Insurance", "$1,240.50", "Yes"],
                    ["2026-03-21", "City of Portland", "Licenses", 135.25, None]]
            fmt = "csv" if "csv" in text.lower() else "xlsx"
            call = {"id": "call_4", "type": "function", "function": {"name": "create_document", "arguments": json.dumps({"title": "Expenses 2026", "format": fmt, "rows": rows})}}
        elif "pdf" in text.lower() or "document" in text.lower() or "text file" in text.lower():
            content = ("# Year end summary\n\nPrepared from the **Ledger** for the owners. Figures are for the year so far.\n\n## Profit and loss\n\n"
                       "| | Amount |\n|---|---|\n| Income | $48,250.00 |\n| Expenses | $19,430.75 |\n| **Net** | **$28,819.25** |\n\n## What stands out\n\n"
                       "- Income is up on last year, mostly from *two new customers*.\n- Supplies cost less than budgeted.\n   - Paper and ink: $412.10\n   - Postage: $96.00\n\n"
                       "## To do before January 31\n\n1. Send the 1099 forms.\n2. File the annual report with the state.\n3. Pay the fourth estimated tax payment.\n\n"
                       "> Figures come from the ledger as it stands today; a late statement can still change them.\n\n---\n\nSee <u>Finances → Reports</u> in the app for the charts, or https://www.irs.gov for the forms.")
            fmt = "text" if "text" in text.lower() else "pdf"
            call = {"id": "call_3", "type": "function", "function": {"name": "create_document", "arguments": json.dumps({"title": "Year end summary", "format": fmt, "content": content})}}
        elif "expense" in text.lower():
            call = {"id": "call_2", "type": "function", "function": {"name": "propose_add_transaction", "arguments": json.dumps({"date": "2026-12-24", "type": "Expense", "counterparty": "Office Depot", "amountDollars": 42})}}
        else:
            call = {"id": "call_1", "type": "function", "function": {"name": "get_profit_and_loss", "arguments": "{}"}}
        self.send(reply({"role": "assistant", "content": None, "tool_calls": [call]}))

HTTPServer(("127.0.0.1", int(sys.argv[1])), H).serve_forever()
