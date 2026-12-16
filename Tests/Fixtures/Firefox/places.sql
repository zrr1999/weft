CREATE TABLE moz_places (id INTEGER PRIMARY KEY, url TEXT, title TEXT);
CREATE TABLE moz_bookmarks (id INTEGER PRIMARY KEY, type INTEGER, fk INTEGER, parent INTEGER, position INTEGER,
                            title TEXT, guid TEXT, dateAdded INTEGER);
INSERT INTO moz_places VALUES (1, 'https://example.com/news', 'News'), (2, 'file:///Users/me/notes.html', 'Notes'),
    (3, 'javascript:void(document.title)', ''), (4, 'about:preferences', ''), (5, 'place:sort=8&maxResults=10', ''),
    (6, 'about:blank', ''), (7, 'blob:https://example.com/5f1c', ''), (8, 'place:type=6', ''), (9, 'javascript:alert(1)', '');
INSERT INTO moz_bookmarks VALUES (1, 2, NULL, 0, 0, '', 'root________', 0), (3, 2, NULL, 1, 0, 'toolbar', 'toolbar_____', 0),
    (10, 1, 1, 3, 0, 'News', 'b10', 0), (11, 1, 2, 3, 1, 'Notes', 'b11', 0), (12, 1, 3, 3, 2, 'Bookmarklet', 'b12', 0),
    (13, 1, 4, 3, 3, 'Settings', 'b13', 0), (14, 1, 5, 3, 4, 'Most Visited', 'b14', 0), (15, 1, 6, 3, 5, 'Blank', 'b15', 0),
    (16, 1, 7, 3, 6, 'Download', 'b16', 0), (17, 2, NULL, 3, 7, 'Smart', 'b17', 0), (18, 1, 8, 17, 0, 'Recent Tags', 'b18', 0),
    (19, 2, NULL, 3, 8, 'Tools', 'b19', 0), (20, 1, 9, 19, 0, 'Alert', 'b20', 0);
