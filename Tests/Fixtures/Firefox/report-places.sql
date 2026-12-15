CREATE TABLE moz_places(id INTEGER PRIMARY KEY, url TEXT, title TEXT);
CREATE TABLE moz_bookmarks(id INTEGER PRIMARY KEY, type INTEGER, fk INTEGER, parent INTEGER, position INTEGER, title TEXT, dateAdded INTEGER, guid TEXT);
INSERT INTO moz_places VALUES (1, 'https://example.com/docs', 'Docs'), (2, 'weft://settings', NULL), (3, 'place:sort=8&maxResults=10', NULL);
INSERT INTO moz_bookmarks VALUES (1, 2, NULL, 0, 0, '', 0, 'root________'), (2, 2, NULL, 1, 0, 'toolbar', 0, 'toolbar_____'),
    (3, 1, 1, 2, 0, 'Docs', 0, 'b1'), (4, 1, 2, 2, 1, 'Weft Settings', 0, 'b2'), (5, 1, 3, 2, 2, 'Most Visited', 0, 'b3');
