# frozen_string_literal: true

class FieldSlip
  module Extractor
    # Builds the extraction instructions for one image.
    #
    # The field list and layout-specific reading rules come from the
    # slip's Template; the shared discipline (transcribe, don't invent,
    # what "unreadable" means) lives here.
    #
    # The abbreviation tables come from the project's own ProjectAliases
    # rather than being written into the prompt: a foray's walk numbers
    # and member initials already live there (see #4932), they change
    # between forays, and every alias an admin adds while reviewing
    # improves the next extraction. The 2025 script hardcoded the
    # equivalent 2025 site list, which is why it could not be reused.
    class Prompt
      MAX_ALIASES = 60
      MAX_PEOPLE = 100

      def initialize(context)
        @context = context
        @template = context.template
      end

      def to_s
        [preamble, field_rules, location_table, user_table, people_list,
         date_rule, output_format].compact.join("\n\n")
      end

      private

      # The image may be a specimen photo rather than a slip: an
      # observation carries several photos and only some show one. And
      # a slip that IS there may be printed on some other event's form:
      # without the mismatch escape hatch, its boxes get force-fit onto
      # this template's field list. In either case the tables further
      # down -- there to help read handwriting -- must not become the
      # source of the answer: a run has already returned a full
      # location name lifted verbatim out of the location table for a
      # photo containing no slip at all.
      def preamble
        "Extract the data written on this mushroom field slip. The slip " \
          "is a printed form; most values are handwritten. Ignore the " \
          "specimen photographed beside it -- do not identify the " \
          "mushroom yourself, only transcribe what the slip says.\n\n" \
          "The slip should be #{@template.layout}\n\n" \
          "If this image does not show a field slip, set \"slip_present\" " \
          "to false and every field to null. If it shows a field slip " \
          "printed on a DIFFERENT form than the one described above, set " \
          "\"slip_present\" to true, \"template_matched\" to false, and " \
          "every field to null -- do not map another form's boxes onto " \
          "these fields. Do not infer any value from the tables below " \
          "-- they are reading aids for handwriting that is actually in " \
          "the image, never a source of answers."
      end

      def field_rules
        <<~RULES.strip
          Fields to extract, using exactly these keys:
          #{@template.fields.keys.map { |f| "  - #{f}" }.join("\n")}

          Rules:
          - Transcribe what is written. Do not correct spelling or
            expand a name you are unsure of.
          - Use null for a field you cannot give a value for, whether
            its box is empty or its writing cannot be made out. Most
            slips leave several boxes empty; some fill in only one.
          - List in "unreadable" only those fields that DO have
            writing you could not recover -- cut off by the edge of
            the photo, blurred, obscured, or washed out by glare. A
            box the collector left empty is not unreadable. Getting
            this right decides whether another photo is worth
            consulting for that field.
          - "#{@template.code_field}" is printed, not handwritten, and
            looks like #{code_example}. It also appears in the QR code.
          #{@template.field_rules}
        RULES
      end

      def code_example
        @context.field_slip_code.presence || "NEMF-10222"
      end

      # Walk numbers and site abbreviations, straight from the project.
      def location_table
        rows = alias_rows("Location")
        return nil if rows.empty?

        "\"#{@template.location_field}\" is usually a walk number or " \
          "site abbreviation. Map it to the full location name using " \
          "this table, and return the FULL NAME:\n#{rows}\n" \
          "If the written value is not in the table, return it " \
          "verbatim -- do not guess which site was meant."
      end

      # Initials for Collector / ID By. Same reasoning: return the
      # abbreviation verbatim when it is not in the table, so the
      # reviewer sees an unknown one rather than a plausible wrong name.
      # The table is a reading aid, not a substitution rule. Expanding
      # "dcs" to "Dorothy Smullen" destroys the value: the initials
      # resolve to a User two ways (this alias table, and a login
      # lookup) while the expanded display name resolves neither, so MO
      # can no longer link the note to the person. Transcribe; MO
      # expands.
      def user_table
        rows = alias_rows(%w[User Participant])
        return nil if rows.empty?

        "\"Collector\" and \"ID By\" are often initials. This project " \
          "uses:\n#{rows}\n" \
          "Use the table only to read the handwriting. Return what is " \
          "WRITTEN -- the initials, not the expanded name."
      end

      # People already on the project's Observations. A name written
      # out in full is often one of them, misspelled or abbreviated;
      # initials stay as written, for the alias table to resolve.
      def people_list
        names = @context.participant_names(MAX_PEOPLE)
        return nil if names.empty?

        "People on this project who may be the \"Collector\" or " \
          "\"ID By\":\n#{names.map { |name| "  #{name}" }.join("\n")}\n" \
          "If a name written out in full is one of these people, return " \
          "the name as listed. Return initials as written. If you are " \
          "not sure which person is meant, return what is written and " \
          "give that field \"low\" confidence."
      end

      def alias_rows(target_types)
        @context.aliases(target_types).first(MAX_ALIASES).map do |name, full|
          "  #{name} = #{full}"
        end.join("\n")
      end

      # The foray's own dates beat a hardcoded month: a slip dated
      # outside them is far more likely misread than real.
      def date_rule
        range = @context.date_range
        return "Return \"Date\" as YYYY-MM-DD." unless range

        "Return \"Date\" as YYYY-MM-DD. This event ran " \
          "#{range.first} to #{range.last}; a date outside that range " \
          "is probably a misreading, so re-check it before answering. " \
          "Slips often write only a month and day."
      end

      def output_format
        <<~FORMAT.strip
          Return ONLY a JSON object, with no markdown fence, of the form:

          {
            "slip_present": true | false,
            "template_matched": true | false,
            "fields": { <each key above>: <string or null> },
            "confidence": { <each key above>: "high" | "medium" | "low" },
            "unreadable": [ <keys written on the slip but not recoverable> ],
            "notes": "anything about readability worth a reviewer knowing"
          }
        FORMAT
      end
    end
  end
end
