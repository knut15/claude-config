#!/usr/bin/env python3
"""Read-only Sentry issue lookup for debugging (Python 3 standard library only).

  sentry_issues.py issues [--org ORG] [--project SLUG] [--query "is:unresolved"] [--period 24h] [--limit 10] [--sort freq]
  sentry_issues.py event ISSUE_ID [--org ORG] [--event latest|oldest|recommended|<event id>]

Auth: SENTRY_AUTH_TOKEN (needs event:read). ORG defaults to SENTRY_ORG, PROJECT to SENTRY_PROJECT.
Base URL: SENTRY_URL (default https://sentry.io; use your region/self-hosted URL when needed).
Only GET requests are sent. The token is never printed. User e-mail, IP address, username, cookies and
request headers are removed from the output, and stack-frame local variables are dropped.
"""
import argparse
import json
import os
import sys
import urllib.error
import urllib.parse
import urllib.request

REDACT_KEYS = {"email", "ip_address", "username", "cookies", "headers", "env", "data", "vars"}


def api(path, params):
    token = os.environ.get("SENTRY_AUTH_TOKEN")
    if not token:
        sys.exit("SENTRY_AUTH_TOKEN is not set. Create a token with event:read and export it in your shell (never paste it into code or chat).")
    base = os.environ.get("SENTRY_URL", "https://sentry.io").rstrip("/")
    query = urllib.parse.urlencode([(k, v) for k, v in params.items() if v not in (None, "")], doseq=True)
    request = urllib.request.Request(base + path + ("?" + query if query else ""),
                                     headers={"Authorization": "Bearer " + token, "Accept": "application/json"})
    try:
        with urllib.request.urlopen(request, timeout=30) as response:
            return json.loads(response.read().decode("utf-8"))
    except urllib.error.HTTPError as exc:
        body = exc.read().decode("utf-8", "replace")[:300]
        sys.exit("Sentry API {} for {}: {}".format(exc.code, path, body.replace(token, "[token]")))
    except urllib.error.URLError as exc:
        sys.exit("Cannot reach Sentry at {}: {}".format(base, exc.reason))


def need(value, name, env):
    if not value:
        sys.exit("{} is required (--{} or {})".format(name, name, env))
    return urllib.parse.quote(value, safe="")


def scrub(value):
    if isinstance(value, dict):
        return {k: ("[removed]" if k in REDACT_KEYS else scrub(v)) for k, v in value.items()}
    if isinstance(value, list):
        return [scrub(v) for v in value]
    return value


def cmd_issues(args):
    org = need(args.org, "org", "SENTRY_ORG")
    params = {"query": args.query, "statsPeriod": args.period, "limit": args.limit, "sort": args.sort,
              "project": args.project or None}
    issues = api("/api/0/organizations/{}/issues/".format(org), params)
    out = [{"id": i.get("id"), "shortId": i.get("shortId"), "title": i.get("title"), "culprit": i.get("culprit"),
            "level": i.get("level"), "status": i.get("status"), "count": i.get("count"), "userCount": i.get("userCount"),
            "firstSeen": i.get("firstSeen"), "lastSeen": i.get("lastSeen"), "project": (i.get("project") or {}).get("slug"),
            "permalink": i.get("permalink")} for i in issues]
    print(json.dumps(out, ensure_ascii=False, indent=2))


def cmd_event(args):
    org = need(args.org, "org", "SENTRY_ORG")
    issue = urllib.parse.quote(args.issue_id, safe="")
    event = api("/api/0/organizations/{}/issues/{}/events/{}/".format(org, issue, urllib.parse.quote(args.event, safe="")), {})
    exceptions = []
    for entry in event.get("entries", []):
        if entry.get("type") != "exception":
            continue
        for value in (entry.get("data") or {}).get("values", []) or []:
            frames = ((value.get("stacktrace") or {}).get("frames") or [])
            exceptions.append({
                "type": value.get("type"), "value": value.get("value"),
                "in_app_frames": [{"filename": f.get("filename"), "function": f.get("function"), "lineNo": f.get("lineNo"),
                                   "colNo": f.get("colNo"), "context": f.get("context")}
                                  for f in frames if f.get("inApp")][-15:],
                "other_frames": len([f for f in frames if not f.get("inApp")]),
            })
    tags = {t.get("key"): t.get("value") for t in event.get("tags", []) if t.get("key") in
            {"environment", "release", "os", "os.name", "browser", "device", "runtime", "url", "transaction", "level", "handled", "mechanism"}}
    out = {"eventID": event.get("eventID"), "groupID": event.get("groupID"), "title": event.get("title"),
           "message": event.get("message"), "culprit": event.get("culprit"), "platform": event.get("platform"),
           "dateCreated": event.get("dateCreated"), "release": (event.get("release") or {}).get("version") if isinstance(event.get("release"), dict) else event.get("release"),
           "tags": tags, "exceptions": exceptions,
           "user": "[removed]" if event.get("user") else None, "contexts": scrub({k: v for k, v in (event.get("contexts") or {}).items()
                                                                                  if k in {"os", "runtime", "browser", "device", "app"}})}
    print(json.dumps(scrub(out) | {"exceptions": exceptions}, ensure_ascii=False, indent=2))


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="cmd", required=True)
    p = sub.add_parser("issues")
    p.add_argument("--org", default=os.environ.get("SENTRY_ORG")); p.add_argument("--project", default=os.environ.get("SENTRY_PROJECT"))
    p.add_argument("--query", default="is:unresolved"); p.add_argument("--period", default="24h")
    p.add_argument("--limit", type=int, default=10); p.add_argument("--sort", default="freq")
    p = sub.add_parser("event"); p.add_argument("issue_id")
    p.add_argument("--org", default=os.environ.get("SENTRY_ORG")); p.add_argument("--event", default="latest")
    args = parser.parse_args()
    if getattr(args, "limit", 1) < 1 or getattr(args, "limit", 1) > 100:
        sys.exit("--limit must be 1..100")
    {"issues": cmd_issues, "event": cmd_event}[args.cmd](args)


if __name__ == "__main__":
    main()
