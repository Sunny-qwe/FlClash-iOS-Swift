#!/usr/bin/env python3
"""Exercise the actual SQLite statements embedded in UsageJournal.swift."""
from pathlib import Path
import re
import sqlite3
import tempfile

source = (Path(__file__).resolve().parents[1]/'ConcordiOS/Models/UsageJournal.swift').read_text(encoding='utf-8')
statements = re.findall(r'"((?:CREATE TABLE|INSERT INTO|SELECT).*?)"', source)
create = [sql for sql in statements if sql.startswith('CREATE TABLE')]
insert = next(sql for sql in statements if sql.startswith('INSERT INTO entries'))
ack = next(sql for sql in statements if sql.startswith('INSERT INTO acknowledgments'))
select_ack = next(sql for sql in statements if sql.startswith('SELECT batch'))
select_rows = next(sql for sql in statements if sql.startswith('SELECT slot'))

with tempfile.TemporaryDirectory(prefix='concord-sql-') as directory:
    db = sqlite3.connect(str(Path(directory)/'usage.sqlite'), isolation_level=None)
    for sql in create:
        db.execute(sql)

    def persist(batch, rows, fail=False):
        db.execute('BEGIN IMMEDIATE')
        try:
            old = db.execute(select_ack, ('core',)).fetchone()
            if batch > (int(old[0]) if old else 0):
                for row in rows:
                    db.execute(insert, row)
                if fail:
                    raise RuntimeError('simulated write failure')
                db.execute(ack, ('core', str(batch)))
            db.execute('COMMIT')
        except Exception:
            db.execute('ROLLBACK')
            raise

    row = ('identity', '应用|a', 'example.com', 'host', '节点|b', 1000, 0, 12, 34)
    persist(10, [row])
    persist(10, [row])
    assert db.execute(select_rows, (0,)).fetchone()[-2:] == (12, 34)
    try:
        persist(11, [row], fail=True)
    except RuntimeError:
        pass
    assert db.execute(select_rows, (0,)).fetchone()[-2:] == (12, 34)
    assert db.execute(select_ack, ('core',)).fetchone() == ('10',)
    persist(11, [row])
    assert db.execute(select_rows, (0,)).fetchone()[-2:] == (24, 68)
    persist(12, [(*row[:-2], 2**63-1, 2**63-1)])
    persist(13, [row])
    assert db.execute(select_rows, (0,)).fetchone()[-2:] == (2**63-1, 2**63-1)
    persist(2**64-1, [])
    assert db.execute(select_ack, ('core',)).fetchone() == (str(2**64-1),)
    assert db.execute(select_rows, (1001,)).fetchall() == []
    assert db.execute('PRAGMA integrity_check').fetchone() == ('ok',)
    db.close()
print('PASS: production SQLite statements, retry deduplication, atomic rollback, saturation, UInt64 batch IDs and integrity')
