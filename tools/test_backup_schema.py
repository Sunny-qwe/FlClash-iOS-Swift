#!/usr/bin/env python3
"""Exercise the production backup DDL and profile insert, optionally against FlClash."""
import argparse
from pathlib import Path
import re
import sqlite3

ROOT = Path(__file__).resolve().parents[1]
source = (ROOT/'ConcordiOS/Models/FlClashBackup.swift').read_text(encoding='utf-8')
version = int(re.search(r'static let databaseVersion = (\d+)', source).group(1))
ddl = source.split('enum FlClashDDL {', 1)[1].split('// MARK: - Decoded snapshot', 1)[0]
tables = re.findall(r'"""\s*(CREATE TABLE.*?)\s*"""', ddl, re.S)
insert = re.search(r'INSERT OR REPLACE INTO profiles\s*\((.*?)\)\s*VALUES\s*\((.*?)\)', source, re.S)
columns = [item.strip().strip('"') for item in insert.group(1).split(',')]
slots = [item.strip() for item in insert.group(2).split(',')]
assert len(columns) == len(slots)
assert r'PRAGMA user_version = \(FlClashBackupSchema.databaseVersion)' in source

db = sqlite3.connect(':memory:')
for statement in tables:
    db.execute(statement)
info = {row[1]: row for row in db.execute('PRAGMA table_info(profiles)')}
assert info['trust_inbounds'][3:5] == (1, '0')
for trusted in (False, True):
    values = []
    for column, slot in zip(columns, slots):
        if slot == 'NULL':
            continue
        assert slot == '?'
        values.append(int(trusted) if column == 'trust_inbounds' else
                      1 if column == 'id' else
                      0 if info[column][2] == 'INTEGER' else '')
    db.execute(insert.group(0), values)
    assert db.execute('SELECT trust_inbounds FROM profiles WHERE id = 1').fetchone() == (int(trusted),)
db.execute(f'PRAGMA user_version = {version}')
assert db.execute('PRAGMA user_version').fetchone() == (version,)
assert db.execute('PRAGMA integrity_check').fetchone() == ('ok',)

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--flclash', type=Path)
args = parser.parse_args()
if args.flclash:
    dart = (args.flclash/'lib/database/database.dart').read_text(encoding='utf-8')
    assert int(re.search(r'int get schemaVersion => (\d+)', dart).group(1)) == version
    generated = (args.flclash/'lib/database/generated/database.g.dart').read_text(encoding='utf-8')
    definitions = re.split(r'class \$\w+Table extends', generated)[1:]
    checked = 0
    for definition in definitions:
        table = re.search(r"static const String \$name = '([^']+)'", definition)
        if not table:
            continue
        definition = definition.split('@override\n  List<GeneratedColumn>', 1)[0]
        expected = set(re.findall(r"GeneratedColumn<[^>]+>\(\s*'([^']+)'", definition))
        assert expected, table.group(1)
        actual = {row[1] for row in db.execute(f'PRAGMA table_info("{table.group(1)}")')}
        assert expected == actual, (table.group(1), expected - actual, actual - expected)
        checked += 1
    assert checked == len(tables), (checked, len(tables))
    print('PASS: pinned FlClash database version and all table columns agree')
db.close()
print(f'PASS: backup schema {version}, {len(tables)} tables, profile insert, trustInbounds round-trip and integrity')
