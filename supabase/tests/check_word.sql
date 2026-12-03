-- Run as the database owner. The inner block always rolls back fixture data.
DO $test$
DECLARE
  test_case record;
  validated_word text;
BEGIN
  BEGIN
    PERFORM set_config('lock_timeout', '4s', true);

    DELETE FROM dictionary_private.active_version;
    DELETE FROM dictionary_private.overrides
    WHERE word IN ('ZXQBA', 'ZXQDI', 'ZXQOV', 'ZXQHO', 'ZXQOT');

    DELETE FROM private.allowed_words WHERE word IN ('ZXQDI', 'ZXQOV', 'ZXQOT', 'ZXQDF');

    INSERT INTO private.allowed_words(word, source)
    VALUES ('ZXQBA', 'starter'), ('ZXQHO', 'room_host_approved')
    ON CONFLICT (word) DO UPDATE SET source = excluded.source;

    INSERT INTO dictionary_private.versions(id, label, status, source, license_approved, expected_count, checksum)
    OVERRIDING SYSTEM VALUE
    VALUES
      (-901, 'check_word test version A', 'ready', 'synthetic', true, 2, 'test-a'),
      (-902, 'check_word test version B', 'ready', 'synthetic', true, 1, 'test-b');

    INSERT INTO dictionary_private.entries(version_id, word)
    VALUES (-901, 'ZXQDI'), (-901, 'ZXQDF'), (-902, 'ZXQOT');

    FOR test_case IN
      SELECT * FROM (VALUES
        (1, 'ZXQBA', true,  NULL::bigint, NULL::boolean),
        (2, 'ZXQDI', false, NULL, NULL),
        (3, 'ZXQDI', true,  -901, NULL),
        (4, 'ZXQBA', false, NULL, NULL),
        (5, 'ZXQHO', true,  NULL, NULL),
        (6, 'ZXQOT', false, NULL, NULL),
        (7, 'ZXQOV', true,  NULL, true),
        (8, 'ZXQDI', false, NULL, false),
        (9, 'ZXQHO', false, NULL, false),
        (10, 'ZXQOT', true, -902, NULL),
        (11, 'ZXQDF', false, NULL, NULL)
      ) AS cases(step, word, allowed, publish_id, override_allowed)
      ORDER BY step
    LOOP
      IF test_case.publish_id IS NOT NULL THEN
        PERFORM dictionary_private.publish_version(test_case.publish_id);
      END IF;

      IF test_case.override_allowed IS NOT NULL THEN
        INSERT INTO dictionary_private.overrides(word, allowed, reason)
        VALUES (test_case.word, test_case.override_allowed, 'synthetic validation test');
      END IF;

      BEGIN
        SELECT private.check_word(jsonb_agg(jsonb_build_object('letter', substr(test_case.word, pos, 1)) ORDER BY pos))
        INTO validated_word
        FROM generate_series(1, char_length(test_case.word)) AS positions(pos);
      EXCEPTION WHEN raise_exception THEN
        IF test_case.allowed OR SQLERRM NOT LIKE '%dicționar%' THEN
          RAISE;
        END IF;
        CONTINUE;
      END;

      IF NOT test_case.allowed OR validated_word IS DISTINCT FROM test_case.word THEN
        RAISE EXCEPTION 'Dictionary case % failed for %', test_case.step, test_case.word;
      END IF;
    END LOOP;

    RAISE SQLSTATE 'PZ001';
  EXCEPTION WHEN SQLSTATE 'PZ001' THEN
    RAISE NOTICE 'All 11 dictionary cases passed';
  END;
END;
$test$;
