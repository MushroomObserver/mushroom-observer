# frozen_string_literal: true

# Only Participants keep a paper_trail log (see ParticipantVersion).
PaperTrail.serializer = PaperTrail::Serializers::JSON
