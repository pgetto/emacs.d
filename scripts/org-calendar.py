#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.11"
# dependencies = ["google-auth-oauthlib>=1.2,<2", "keyring>=25,<27", "requests>=2.32,<3"]
# ///
"""Read today's Work and Perceptive Team events. Run with --authorize once per machine."""

import argparse
import json
import logging
import sys
import tempfile
from datetime import date, datetime, time, timedelta
from pathlib import Path
from urllib.parse import quote

from google.auth.transport.requests import AuthorizedSession, Request
from google.oauth2.credentials import Credentials
from google_auth_oauthlib.flow import InstalledAppFlow

CONFIG = Path.home() / ".config/emacs/calendar"
SCOPES = ["https://www.googleapis.com/auth/calendar.events.readonly"]
SERVICE = "Emacs Google Calendar"


def system_keyring():
    if sys.platform == "darwin":
        from keyring.backends.macOS import Keyring
    elif sys.platform == "linux":
        from keyring.backends.SecretService import Keyring
    else:
        raise RuntimeError("Unsupported system keyring")
    return Keyring()


def credentials(authorize):
    client = json.loads((CONFIG / "client.json").read_text())["installed"]
    store = system_keyring()
    account = client["client_id"]
    if authorize:
        flow = InstalledAppFlow.from_client_config(
            {"installed": client}, SCOPES, autogenerate_code_verifier=True
        )
        creds = flow.run_local_server(
            host="127.0.0.1", port=0, timeout_seconds=300, prompt="consent",
            authorization_prompt_message=None,
        )
        if not creds.refresh_token:
            raise RuntimeError("No refresh token received")
        store.set_password(SERVICE, account, creds.refresh_token)
        return creds

    token = store.get_password(SERVICE, account)
    if not token:
        sys.exit("Run org-calendar.py --authorize first.")
    creds = Credentials(None, refresh_token=token, token_uri=client["token_uri"],
                        client_id=account, client_secret=client["client_secret"], scopes=SCOPES)
    creds.refresh(Request())
    if creds.refresh_token != token:
        store.set_password(SERVICE, account, creds.refresh_token)
    return creds


def events(session, calendar, day, days=1):
    def midnight(d):
        return datetime.combine(d, time.min).astimezone().isoformat()

    url = "https://www.googleapis.com/calendar/v3/calendars/" + quote(calendar, safe="") + "/events"
    params = dict(timeMin=midnight(day), timeMax=midnight(day + timedelta(days=days)),
                  singleEvents="true", orderBy="startTime", showDeleted="false",
                  fields="nextPageToken,items(id,iCalUID,status,summary,start,end,htmlLink,hangoutLink,attendees(self,responseStatus))")
    while True:
        response = session.get(url, params=params, timeout=20, allow_redirects=False)
        if response.status_code != 200:
            sys.exit(f"Calendar request failed (HTTP {response.status_code}). Check account and calendar access.")
        page = response.json()
        for item in page["items"]:
            declined = any(a.get("self") and a.get("responseStatus") == "declined"
                           for a in item.pop("attendees", []))
            if not declined and item.get("status") != "cancelled":
                yield item
        if not page.get("nextPageToken"):
            break
        params["pageToken"] = page["nextPageToken"]


def agenda(calendars, day):
    """Merge copies of an occurrence, preferring Work and retaining Meet links."""
    merged = {}
    for calendar, items in calendars.items():
        for item in items:
            start = item["start"]
            if "date" in start:
                if not start["date"] <= day.isoformat() < item["end"]["date"]:
                    continue
                begin = end = None
            else:
                begin = datetime.fromisoformat(start["dateTime"]).timestamp()
                end = datetime.fromisoformat(item["end"]["dateTime"]).timestamp()
                if begin >= datetime.combine(day + timedelta(days=1), time.min).timestamp() or end <= datetime.combine(day, time.min).timestamp():
                    continue
            key = (item.get("iCalUID") or (calendar, item["id"]), begin or start.get("date"))
            row = merged.setdefault(key, dict(title=" ".join(item.get("summary", "").split()) or "Busy",
                                              start=begin, end=end, url=item.get("htmlLink")))
            if item.get("hangoutLink"):
                row["join"] = item["hangoutLink"]
    return sorted(merged.values(), key=lambda row: row["start"] or 0)


def cache_agenda(result, day):
    # Publish only after both calendars succeeded. NamedTemporaryFile uses mode 0600.
    data = dict(day=day.isoformat(), fetched=datetime.now().timestamp(), events=agenda(result, day))
    with tempfile.NamedTemporaryFile(mode="w", dir=CONFIG, delete=False) as output:
        json.dump(data, output)
    Path(output.name).replace(CONFIG / f"agenda-{day}.json")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--authorize", action="store_true")
    parser.add_argument("--week", action="store_true", help="Cache seven days from the supplied date")
    parser.add_argument("--agenda", action="store_true", help="Update the private daily agenda cache")
    parser.add_argument("--check", action="store_true", help="Print counts only")
    parser.add_argument("--date", type=date.fromisoformat, default=date.today())
    args = parser.parse_args()
    if args.check and (args.week or args.agenda):
        parser.error("--check requires a single uncached query")
    team = (CONFIG / "team-id").read_text().strip()
    with AuthorizedSession(credentials(args.authorize)) as session:
        result = {}
        for name, calendar in [("Work", "primary"), ("Perceptive Team", team)]:
            rows = list(events(session, calendar, args.date, 7 if args.week else 1))
            result[name] = len(rows) if args.check else rows
        if args.week:
            for offset in range(7):
                cache_agenda(result, args.date + timedelta(days=offset))
        elif args.agenda:
            cache_agenda(result, args.date)
        else:
            print(json.dumps(result))


if __name__ == "__main__":
    # Keep OAuth callback URLs and token errors out of subprocess logs.
    logging.disable(logging.CRITICAL)
    try:
        main()
    except Exception as error:
        sys.exit(f"Calendar {type(error).__name__}. Check client.json, team-id, system keyring and authorization.")
