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

  # The full reference to the work holding the protologue, e.g.
  #   Lamarck, J.B.A.P. de. 1783. Encyclopédie Méthodique, Botanique.
  #   1(1):1-344
  def bibliography
    Array(@data["bibliographyinfo"]).first&.dig("name")&.squish.presence
  end

  def bibliography_year
    bibliography&.[](/\b(1[5-9]\d\d|20\d\d)\b/, 1)
  end

  # The title between the year and the volume, e.g.
  # "Encyclopédie Méthodique, Botanique".
  def bibliography_journal
    bibliography&.[](/\b\d{4}\.\s{1,5}(.{1,300}?)\.\s{1,5}[\dIVXL(]/, 1)
  end

  # [[rank, name], ...], one name per rank, leaving out ranks MO lacks
  # and anything MO would not accept at that rank.
  def classification_lines
    Array(@data["classification"]).filter_map do |entry|
      rank = RANKS[entry["rank"]]
      name = entry["name"]&.squish
      [rank, name] if rank && IndexFungorum::Record.classifiable?(rank, name)
    end.uniq(&:first)
  end
end
