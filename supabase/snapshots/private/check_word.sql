CREATE OR REPLACE FUNCTION private.check_word(cells jsonb)
 RETURNS text
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
DECLARE
  v_word text;
  v_version_id bigint;
  v_allowed boolean;
BEGIN
  SELECT string_agg(cell->>'letter', '' ORDER BY ord)
  INTO v_word
  FROM jsonb_array_elements(cells) WITH ORDINALITY AS letters(cell, ord);

  IF coalesce(char_length(v_word), 0) < 2 THEN
    RAISE EXCEPTION 'Cuvântul trebuie să aibă minimum 2 litere';
  END IF;

  SELECT overrides.allowed INTO v_allowed
  FROM dictionary_private.overrides
  WHERE overrides.word = v_word;

  IF v_allowed IS NULL THEN
    SELECT active.version_id INTO v_version_id
    FROM dictionary_private.active_version AS active
    WHERE active.singleton;

    IF v_version_id IS NULL THEN
      v_allowed := EXISTS (
        SELECT 1 FROM private.allowed_words AS beta WHERE beta.word = v_word
      );
    ELSE
      v_allowed := EXISTS (
        SELECT 1 FROM dictionary_private.entries AS entries
        WHERE entries.version_id = v_version_id AND entries.word = v_word
      ) OR EXISTS (
        SELECT 1 FROM private.allowed_words AS local_words
        WHERE local_words.word = v_word
          AND (local_words.source = 'room_host_approved' OR EXISTS (
            SELECT 1 FROM public.word_requests AS requests
            WHERE requests.word = v_word AND requests.decision = 'approved'
          ))
      );
    END IF;
  END IF;

  IF NOT v_allowed THEN
    RAISE EXCEPTION 'Cuvântul % nu este în dicționar', v_word;
  END IF;

  RETURN v_word;
END;
$function$;
