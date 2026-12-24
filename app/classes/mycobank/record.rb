# frozen_string_literal: true

# One MycoBank name record from a name search, with its classification
# expanded into linked records that each state their rank.
class Mycobank::Record
  # MycoBank's rank codes for MO's ranks. Codes for ranks MO lacks, such
  # as subregn. (subkingdom) and f.sp. (forma specialis), are left out.
  RANKS = {
    "regn." => "Kingdom",
    "div." => "Phylum",
    "subdiv." => "Subphylum",
    "cl." => "Class",
    "subcl." => "Subclass",
    "ordo" => "Order",
    "subordo" => "Suborder",
    "fam." => "Family",
    "subfam." => "Subfamily",
    "tr." => "Tribe",
    "subtr." => "Subtribe",
    "gen." => "Genus",
    "subgen." => "Subgenus",
    "sect." => "Section",
    "subsect." => "Subsection",
    "ser." => "Series",
    "stirps" => "Stirps",
    "sp." => "Species",
    "subsp." => "Subspecies",
    "var." => "Variety",
    "f." => "Form"
  }.freeze

  def initialize(data)
    @data = data
  end

  # Index Fungorum's record number for the same name.
  def mycobank_nr
    @data["mycobankNr"]
  end

  def text_name
    @data["name"]&.squish
  end

  def year
    @data["yearOfEffectivePublication"].presence
  end

  # The full reference to the work holding the protologue.
  def bibliography
    Array(@data["bibliographyinfo"]).first&.dig("name")&.squish.presence
  end

  # The MycoBank number of the name MB accepts for this one.
  def current_name_nr
    synonymy.dig("currentName", "mycobankNr")
  end

  # {mycobank_nr => year} for the names MB links to this one.
  # MB gives no usable name for them.
  def synonyms
    synonym_entries.filter_map do |entry|
      number = entry["mycobankNr"]
      next if number.nil? || number == mycobank_nr

      [number, entry["yearOfEffectivePublication"].presence]
    end.to_h
  end

  # [[rank, name], ...], one name per rank, leaving out ranks MO lacks
  # and anything MO would not accept at that rank.
  def classification_lines
    Array(@data["classification"]).filter_map do |entry|
      rank = RANKS[entry["rank"]]
      name = entry["name"]&.squish
      next unless rank

      [rank, name] if NameCompletion::Classification.classifiable?(rank, name)
    end.uniq(&:first)
  end

  private

  def synonymy
    @data["synonymy"] || {}
  end

  # Its current name, basionym, and synonyms.
  def synonym_entries
    second = Array(synonymy["taxonSynonyms"]).
             flat_map { |entry| [entry, *Array(entry["secondLevel"])] }
    [synonymy["currentName"], synonymy["basionym"],
     *Array(synonymy["obligateSynonyms"]), *second].compact
  end
end
