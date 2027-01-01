# frozen_string_literal: true

class Inat
  # Puts an import copy of an iNat record in the Occurrence of the
  # foray (native) Observation of the same specimen. The native's
  # Occurrence is the keeper, so its field slip and its primary
  # survive; an Occurrence the copy was already in is merged into it.
  class NativeLink
    def self.link!(native:, reflection:, user:)
      new(native: native, reflection: reflection, user: user).link!
    end

    def initialize(native:, reflection:, user:)
      @native = native
      @reflection = reflection
      @user = user
    end

    def link!
      return if @reflection.occurrence_id == @native.occurrence_id

      if @reflection.occurrence_id
        Occurrence.merge!(@native.occurrence, @reflection.occurrence, @user)
      else
        @reflection.update!(occurrence: @native.occurrence)
        Occurrence.touch_primary(@native.occurrence, exclude: [@reflection],
                                                     user: @user)
        @native.occurrence.recalculate_consensus!(@user)
      end
      adopt_reflection_location
    end

    private

    # The native was usually created in the id room with a rough
    # default location; the reflection carries iNaturalist's resolved
    # one. Adopt it onto the native when iNat did not obscure it and it
    # differs. update_columns: a location correction
    # on an existing observation should not email its watchers or churn
    # its RssLog. gps_dubious is copied -- the native adopts the
    # reflection's coords and location, so it inherits its status.
    def adopt_reflection_location
      return if @reflection.gps_hidden || @reflection.lat.nil? ||
                @reflection.lng.nil?
      return if same_location?

      @native.update_columns(adopted_location_attributes)
    end

    # update_columns bypasses check_hidden, which would force gps_hidden
    # true for a hidden location; honor it here so a hidden adopted
    # location can't leave gps_hidden false.
    def adopted_location_attributes
      {
        lat: @reflection.lat, lng: @reflection.lng, alt: @reflection.alt,
        location_id: @reflection.location_id, where: @reflection.where,
        gps_hidden: @reflection.location&.hidden || false,
        gps_dubious: @reflection.gps_dubious,
        updated_at: Time.zone.now
      }
    end

    def same_location?
      @native.location_id == @reflection.location_id &&
        @native.lat && @reflection.lat &&
        (@native.lat - @reflection.lat).abs <= 0.0001 &&
        (@native.lng.to_f - @reflection.lng.to_f).abs <= 0.0001
    end
  end
end
