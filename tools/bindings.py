"""Assign live field identifiers to the geometry captured by main.swift's fixture."""
import json
from pathlib import Path

fields = [
    ("79.4V  62.3 km", "{range}"), ("SE 128°", "{heading}"), ("62.3 km", "{range}"),
    ("19:42", "{clock}"), ("12:12", "{time}"), ("12.34", "{trip2}"), ("12.3", "{trip1}"),
    ("67.8", "{peak}"), ("31.2", "{mean}"), ("-765 W", "{regen}"), ("3.4 kW", "{peakPower}"),
    ("3500 W", "{reference}"), ("3421 W", "{peakWattsUnit}"), ("3421","{peakWatts}"),
    ("1456 W","{wattsUnit}"), ("1456","{watts}"), ("87%","{batteryPct}"),
    ("287 m","{altitude}"), ("-0.37","{g}"), ("+12.5","{delta}"),
    ("模拟骑行","{source}"), ("充足","{chargeState}"), ("SPORT  kW","{powerCaption}"),
    ("SPORT","{level}"), ("运动","{levelCN}")]
single = {"SE":"{compass}","87":"{battery}","1.5":"{powerNumber}","kW":"{powerUnit}","43":"{speedInt}",".7":"{speedDec}","44":"{speed}","68":"{peakInt}","31":"{meanInt}"}

def bind(path):
    presets=json.loads(path.read_text())
    for rows in presets.values():
        for row in rows:
            text,x,y=row[:3]
            if path.parent.name=='blade' and y in [415,404,317]:
                row[0]='{mark'+str(round((x-74)/744*3) if x in [74,818] else (1 if x<500 else 2))+'}'
                continue
            if path.parent.name=='virtualCockpit' and x in [51,54,68,66] and y in [119,147,188,209]:
                row[0]={119:'{auxTitle}',147:'{aux}',188:'{auxUnit}',209:'{auxRef}'}[y];continue
            if text in ['S','D']: row[0]='{band}';continue
            if text=='减速': row[0]='{state}' if path.parent.name=='virtualCockpit' else '{direction}';continue
            if text in single: row[0]=single[text];continue
            for a,b in fields: text=text.replace(a,b)
            row[0]=text
    path.write_text(json.dumps(presets,ensure_ascii=False,separators=(',',':')))

if __name__=='__main__':
    for file in (Path(__file__).resolve().parents[1]/'android/app/src/main/assets').glob('*/text.json'): bind(file)
