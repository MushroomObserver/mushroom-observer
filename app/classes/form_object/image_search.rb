# frozen_string_literal: true

# Backs `Views::Controllers::Images::Reuse::Index::PatternFilter` —
# the one-field form that filters the reuse grid by
# `Image.pattern`-style text (which already exact-matches a numeric
# image id, so this covers both cases).
class FormObject::ImageSearch < FormObject::Base
  attribute :pattern, :string
end
