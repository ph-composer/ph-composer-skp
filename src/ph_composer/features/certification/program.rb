# frozen_string_literal: true

module PhComposer
  module Certification
    # The Phius certification programs a Building Segment may name, newest first, and every fact PH-Composer knows
    # of each. Read a program's facts from here rather than from its id or label. A Segment's own program id is
    # `values.program` in `Segment.read`, and `program` in each record of the export section's projection.
    module Program
      # `label` is its name on screen and in the report, `edition` the year of its Phius standard, `honeybee_ph` its
      # value in the pinned honeybee-ph PhiusBuildingCertificationProgram, whose number PHX writes to METr, and
      # `wufi_passive` the id of the program PHX writes to WUFI-Passive instead, or null where it writes this one.
      # `grid_electricity` is its source energy factor for grid electricity by country, the United States first, and
      # `factor_source` where Phius publishes it: empty and null where PH-Composer knows no published factor. `level`
      # is `core` or `zero` for a Phius CORE or ZERO program, null for one of neither.
      Facts = Struct.new(:label, :edition, :honeybee_ph, :wufi_passive, :grid_electricity, :factor_source, :level,
                         keyword_init: true)
      GRID_2024 = { :grid_electricity => { "United States" => 2.014, "Canada" => 1.96, "Japan" => 2.77 }.freeze,
                    :factor_source => "Phius Certification Guidebook v25.1.0, section 1.4.4.2" }.freeze
      GRID_2021 = { :grid_electricity => { "United States" => 1.832, "Canada" => 1.96, "Japan" => 2.77 }.freeze,
                    :factor_source => "Phius Certification Guidebook v3.2, section 6.2.3" }.freeze
      GRID_2018 = { :grid_electricity => { "United States" => 2.8, "Canada" => 1.96 }.freeze,
                    :factor_source => "Phius 2021 Standard Setting Documentation v1.1, section 4.3.2.2" }.freeze
      GRID_UNKNOWN = { :grid_electricity => {}.freeze, :factor_source => nil }.freeze

      # WUFI-Passive has no Phius 2024 program: the Phius Certification Guidebook v25.1.0, Table 1.4.4.1.0, enters
      # the 2021 program of the same level, and its source energy target is then not the Phius 2024 one.
      ALL = {
        "phius_2024_core" => Facts.new(:level => "core", :label => "Phius 2024 CORE", :edition => 2024,
                                       :honeybee_ph => "9-PHIUS 2024 CORE", :wufi_passive => "phius_2021_core",
                                       **GRID_2024),
        "phius_2024_zero" => Facts.new(:level => "zero", :label => "Phius 2024 ZERO", :edition => 2024,
                                       :honeybee_ph => "10-PHIUS 2024 ZERO", :wufi_passive => "phius_2021_zero",
                                       **GRID_2024),
        "phius_2021_core" => Facts.new(:level => "core", :label => "Phius 2021 CORE", :edition => 2021,
                                       :honeybee_ph => "7-PHIUS 2021 CORE",
                                       **GRID_2021),
        "phius_2021_zero" => Facts.new(:level => "zero", :label => "Phius 2021 ZERO", :edition => 2021,
                                       :honeybee_ph => "8-PHIUS 2021 ZERO",
                                       **GRID_2021),
        "phius_2018_core" => Facts.new(:level => "core", :label => "Phius 2018 CORE", :edition => 2018,
                                       :honeybee_ph => "5-PHIUS 2018 CORE",
                                       **GRID_2018),
        "phius_2018_zero" => Facts.new(:level => "zero", :label => "Phius 2018 ZERO", :edition => 2018,
                                       :honeybee_ph => "6-PHIUS 2018 ZERO",
                                       **GRID_2018),
        "phius_2018" => Facts.new(:label => "Phius 2018", :edition => 2018, :honeybee_ph => "3-PHIUS 2018",
                                  **GRID_2018),
        "phius_2015" => Facts.new(:label => "Phius 2015", :edition => 2015, :honeybee_ph => "2-PHIUS 2015",
                                  **GRID_UNKNOWN)
      }.each_value(&:freeze).freeze

      module_function

      # The facts of the program an export result names by its honeybee-ph value.
      def exported(honeybee_ph)
        ALL.each_value.find { |facts| facts.honeybee_ph == honeybee_ph } ||
          raise(KeyError, "no certification program exports as #{honeybee_ph}")
      end
    end
  end
end
