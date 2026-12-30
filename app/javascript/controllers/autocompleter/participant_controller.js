import BaseAutocompleterController, {
  AUTOCOMPLETER_TARGETS, AUTOCOMPLETER_OUTLETS
} from "controllers/autocompleter/base_controller"

/**
 * ParticipantAutocompleterController - Autocompleter for Participants,
 * the people who collect and identify Observations.
 *
 * Uses unordered matching (words can appear in any order), like users.
 */
export default class ParticipantAutocompleterController extends BaseAutocompleterController {
  // Must redeclare static properties - JavaScript doesn't inherit them
  static targets = AUTOCOMPLETER_TARGETS
  static outlets = AUTOCOMPLETER_OUTLETS

  getTypeConfig() {
    return {
      TYPE: "participant",
      model: "participant",
      UNORDERED: true
    }
  }

  populateMatchesForType() {
    this.populateUnordered()
  }
}
