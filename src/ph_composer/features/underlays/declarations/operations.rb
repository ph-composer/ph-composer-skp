# frozen_string_literal: true

module PhComposer
  module Underlays
    # What Underlays registers for CU-02: choose a drawing file, import, mark, fit, place, rename, remove and split
    # it, the reads that list underlays, a drawing's Edges and the selection, and the view commands that show, hide and
    # locate one (context/CONTRACTS.md, "Underlays"). Every write is one native Undo step.
    module Registration
      extend SchemaShapes

      PREFIX = FEATURE_ID
      TEXT = { "type" => "string" }.freeze
      NUMBER = { "type" => "number" }.freeze
      COUNT = { "type" => "integer", "minimum" => 0 }.freeze
      ID = SchemaShapes.id(Schema::ID_PREFIX, "The underlay, as #{PREFIX}.list returns it.")
      NAME = { "type" => "string", "pattern" => "^\\s*\\S[\\s\\S]*$", "maxLength" => 200 }.freeze
      ROOT_PATH = { "type" => "array", "items" => { "type" => "integer" }, "minItems" => 1, "maxItems" => 1,
                    "description" => "The Group's root path: its persistent id." }.freeze
      CHOOSE = Declarations::Approval.new(:kind => "open_file", :title => "Import CAD drawing",
                                          :filter => "CAD drawings|*.dxf;*.dwg||").freeze
      CHOSEN = object({
        "file_id" => described(TEXT, "Names the chosen file to #{PREFIX}.import in this session."),
        "file_name" => described(TEXT, "The file's name, never its folder."),
        "size_bytes" => { "type" => "integer", "minimum" => 0 },
        "sha256" => Schema::SHA256
      })
      SOURCE = object({
        "file_name" => described(Schema::FILE_NAME.merge("maxLength" => 255), "The file's name, never its folder."),
        "source_sha256" => described(Schema::SHA256, "The file's SHA-256, in lower case.")
      })
      TYPED = object({
        "point_1_m" => Schema::POINT_3D.merge("x-unit" => "m", "description" => "X, Y and height of point 1."),
        "distance_m" => { "type" => "number", "exclusiveMinimum" => 0, "x-unit" => "m",
                          "description" => "The true distance from point 1 to point 2." },
        "angle_deg" => { "type" => %w[number null],
                         "description" => "Point 2's direction from the red axis, anticlockwise; absent or null for " \
                                          "a plan as drawn. An upright drawing needs it." }
      }, :optional => ["angle_deg"])
      FIT_PROPERTIES = {
        "kind" => { "type" => "string", "enum" => Schema::KINDS,
                    "description" => "plan lies flat at point 1's height; upright stands on the plane through the " \
                                     "two Model points." },
        "drawing_m" => Schema::PAIR_2D.merge("x-unit" => "m",
                                             "description" => "The two picked points in the drawing's coordinates."),
        "model_m" => Schema::PAIR_3D.merge("x-unit" => "m", "description" => "Where they go in the Model. Give this " \
                                                                             "or typed."),
        "typed" => described(TYPED, "Point 1, the distance and the angle, typed. Give this or model_m.")
      }.freeze
      FIT_PARAMS = object(FIT_PROPERTIES, :optional => %w[model_m typed])
      FIT_RESULT = object({
        "kind" => FIT_PROPERTIES.fetch("kind"), "drawing_m" => Schema::PAIR_2D, "model_m" => Schema::PAIR_3D,
        "swapped" => described({ "type" => "boolean" }, "The points were used right to left, as the drawing reads."),
        "scale" => described(NUMBER, "The scale used."), "measured_scale" => NUMBER,
        "exact" => described({ "type" => "boolean" }, "The measured scale was taken as exactly 1 or a unit slip."),
        "slip" => { "type" => %w[object null], "additionalProperties" => false,
                    "properties" => { "drawn" => TEXT, "read" => TEXT, "factor" => NUMBER },
                    "description" => "The units mixed up, drawn in and read as, or null." },
        "turn_deg" => NUMBER, "normal" => Schema::POINT_3D, "rise" => NUMBER,
        "point_2_off_m" => NUMBER.merge("x-unit" => "m"),
        "matrix" => { "type" => "array", "items" => NUMBER, "minItems" => 16, "maxItems" => 16,
                      "description" => "The Group's transformation, column by column, translation in metres." },
        "warnings" => list({ "type" => "string", "enum" => %w[scaled not_level point_2_off] })
      })
      FIT_REFUSES = %w[underlay.points_coincide underlay.points_not_level validation.failed].freeze
      CHANGED = %w[target.not_found target.ambiguous target.changed underlay.group_open].freeze
      ROW = object({
        "id" => { "type" => %w[string null] }, "entity_path" => ROOT_PATH,
        "readable" => described({ "type" => "boolean" }, "False when the mark cannot be read; the Group is still " \
                                                         "passed by."),
        "name" => TEXT, "kind" => { "type" => %w[string null] }, "file_name" => { "type" => %w[string null] },
        "source_sha256" => { "type" => %w[string null],
                             "description" => "The SHA-256 of the file the drawing came from. A file of the same " \
                                              "name with another one is a different version. Null when the source " \
                                              "is not known." },
        "placed" => { "type" => "boolean" }, "fit" => Schema::FIT.merge("type" => %w[object null]),
        "placement" => { "type" => %w[object null],
                         "description" => "height_m for a plan; for an upright drawing also line_m, its line in " \
                                          "plan, and normal, the way it faces; and point_2_off_m, how far point " \
                                          "2 landed from its target when over 1.6 mm, else null. Null until " \
                                          "placed." },
        "tag_name" => { "type" => %w[string null] }, "shown" => { "type" => "boolean" },
        "locked" => { "type" => "boolean" },
        "drawing_state" => { "type" => "string",
                             "description" => "Changes whenever the drawing may have moved or changed; compare it " \
                                              "with grid.check's to tell whether a check still holds." }
      })
      EDGE = { "type" => "array", "items" => Schema::POINT_2D, "minItems" => 2, "maxItems" => 2 }.freeze
      SELECTION_ROW = object({
        "entity_path" => ROOT_PATH, "name" => TEXT, "marked" => { "type" => "boolean" },
        "markable" => { "type" => "boolean" }, "code" => { "type" => %w[string null] },
        "message" => { "type" => %w[string null] }
      })
      VISIBLE = { "type" => "boolean", "description" => "True shows the underlay's tag; false hides it." }.freeze
      VIEWS = list(object({
        "name" => described(NAME, "The view's name, for its Group and its tag."),
        "box_m" => described(Schema::PAIR_2D, "Two opposite corners in the drawing's own coordinates, metres, as " \
                                              "#{PREFIX}.edges.list reads them.")
      })).merge("minItems" => 1, "maxItems" => 50).freeze
      EDGES_TAKEN = described(COUNT, "How many of the sheet's Edges the view takes. Of two with the same ends one is " \
                                     "drawn, and one under 0.002 in long may merge into a point beside it.").freeze
      EXAMPLE_ID = "und_Ab12Cd34Ef56"
      EXAMPLE_FIT = { "kind" => "plan", "drawing_m" => [[0, 0], [9.144, 0]],
                      "model_m" => [[0, 0, 3.2], [9.144, 0, 3.2]] }.freeze

      module_function

      def install(feature)
        install_import(feature)
        install_mark(feature)
        install_place(feature)
        install_edits(feature)
        install_split(feature)
        install_lists(feature)
        install_reads(feature)
        install_view(feature)
      end

      def install_import(feature)
        feature.setup_command("#{PREFIX}.files.choose",
                              :description => "Choose one DXF or DWG drawing in a native picker. Reads its name, " \
                                              "size and SHA-256 and keeps it for this session under a file_id; the " \
                                              "result never names its folder.",
                              :refuses => %w[underlay.file_unsupported underlay.import_failed],
                              :params => object({}), :result => CHOSEN, :examples => [{}],
                              :approval => CHOOSE) do |request|
          Files.choose(request.session, request.approval.path).to_h
        end
        feature.action("#{PREFIX}.import",
                       :description => "Import a chosen drawing as an underlay: a locked Group at the Model root, " \
                                       "flat at the origin as drawn, on a tag of its own in the CAD Underlays " \
                                       "folder, holding Edges only. One Undo step. Refuses a file that changed " \
                                       "since it was chosen. A drawing SketchUp cannot read, one with no Edge left, " \
                                       "or one using a component already in the Model that holds more than Edges " \
                                       "fails with the cause in detail.cause: underlay.import_failed, " \
                                       "underlay.empty or underlay.holds_other.",
                       :refuses => %w[underlay.file_changed underlay.group_open],
                       :params => object({ "file_id" => described(TEXT, "As #{PREFIX}.files.choose returned it."),
                                           "name" => described(NAME, "The underlay's name; the file's name " \
                                                                     "without its extension when absent.") },
                                         :optional => ["name"]),
                       :result => object({ "id" => ID, "name" => TEXT, "file_name" => TEXT }),
                       :undo_name => "Import Underlay",
                       :side_effects => "Imports the drawing and adds a Group, a tag and, when absent, the CAD " \
                                        "Underlays tag folder.",
                       :examples => [{ "file_id" => "ulf_Ab12Cd34Ef56" }]) do |request, proposal|
          Drawing.check_closed!(request.model)
          chosen = Files.fetch!(request.session, request.params.fetch("file_id"))
          name = (request.params["name"] || File.basename(chosen.file_name, ".*")).strip
          name = "Underlay" if name.empty?
          id = Records::Identity.derived(Schema::ID_PREFIX, "model" => request.model.guid,
                                                            "revision" => request.revision, "file" => chosen.file_id)
          proposal.add_step(ImportStep.new(:chosen => chosen, :id => id, :name => name), :scopes => scopes([]))
          { "id" => id, "name" => name, "file_name" => chosen.file_name }
        end
      end

      def install_mark(feature)
        feature.action("#{PREFIX}.mark",
                       :description => "Mark a root Group that holds only Edges, Groups and components, and only " \
                                       "Edges inside them at any depth, as an underlay where it stands: name it, " \
                                       "lock it and put it on a tag of its own. Its contents are left as they are. " \
                                       "Give source to keep which drawing file and version it came from; it is kept " \
                                       "as given, since the file is never read. One Undo step.",
                       :refuses => %w[target.not_found target.ambiguous target.wrong_kind underlay.holds_other
                                      underlay.empty underlay.group_open],
                       :params => object({ "entity_path" => ROOT_PATH,
                                           "name" => described(NAME, "The underlay's name; the Group's own name, " \
                                                                     "or Underlay, when absent."),
                                           "source" => described(SOURCE, "The drawing file the Group came from.") },
                                         :optional => %w[name source]),
                       :result => object({ "id" => ID, "name" => TEXT }), :undo_name => "Mark as Underlay",
                       :side_effects => "Writes the mark, names and locks the Group and adds a tag.",
                       :examples => [{ "entity_path" => [4812] }]) do |request, proposal|
          model = request.model
          Drawing.check_closed!(model)
          path = request.params.fetch("entity_path")
          group = Markable.resolve!(model, path)
          Markable.check!(group, path)
          name = (request.params["name"] || group.name.to_s).strip
          name = "Underlay" if name.empty?
          id = Records::Identity.derived(Schema::ID_PREFIX, "model" => model.guid, "revision" => request.revision,
                                                            "path" => path)
          proposal.add_step(MarkStep.new(:path => path, :id => id, :name => name,
                                         :source => request.params["source"]), :scopes => scopes(path))
          { "id" => id, "name" => name }
        end
      end

      def install_place(feature)
        feature.query("#{PREFIX}.fit",
                      :description => "The fit two drawing points and their Model points, or typed values, give: " \
                                      "the scale used and whether it is 1 or a unit slip, the turn, the way an " \
                                      "upright drawing faces, how far point 2 lands off, and the warnings. Writes " \
                                      "nothing.",
                      :refuses => FIT_REFUSES, :params => FIT_PARAMS, :result => FIT_RESULT,
                      :examples => [EXAMPLE_FIT]) { |request| Reads.fit(request.params).to_h }
        feature.action("#{PREFIX}.place",
                       :description => "Place an underlay by its fit: set the Group's transformation and keep the " \
                                       "points and scale in its mark, so Place again starts from them. One Undo step.",
                       :refuses => (FIT_REFUSES + CHANGED).uniq,
                       :params => object(FIT_PROPERTIES.merge("id" => ID), :optional => %w[model_m typed]),
                       :result => object({ "id" => ID, "fit" => FIT_RESULT }), :undo_name => "Place Underlay",
                       :side_effects => "Moves, turns and scales the Group and writes its mark.",
                       :examples => [EXAMPLE_FIT.merge("id" => EXAMPLE_ID)]) do |request, proposal|
          Drawing.check_closed!(request.model)
          found = existing(request.model, request.params.fetch("id"))
          fit = Reads.fit(request.params)
          proposal.add_step(PlaceStep.new(:id => found.record.fetch("id"), :before => found.record, :fit => fit),
                            :scopes => scopes(found.path))
          { "id" => found.record.fetch("id"), "fit" => fit.to_h }
        end
      end

      def install_edits(feature)
        feature.action("#{PREFIX}.rename",
                       :description => "Rename an underlay's Group and its own tag together; a Group no longer on " \
                                       "the tag its mark names is renamed alone. One Undo step.",
                       :refuses => CHANGED,
                       :params => object({ "id" => ID, "name" => described(NAME, "The new name.") }),
                       :result => object({ "id" => ID, "name" => TEXT }), :undo_name => "Rename Underlay",
                       :side_effects => "Renames the Group and its tag.",
                       :examples => [{ "id" => EXAMPLE_ID, "name" => "First floor" }]) do |request, proposal|
          Drawing.check_closed!(request.model)
          found = existing(request.model, request.params.fetch("id"))
          name = request.params.fetch("name").strip
          proposal.add_step(RenameStep.new(:id => found.record.fetch("id"), :before => found.record, :name => name),
                            :scopes => scopes(found.path))
          { "id" => found.record.fetch("id"), "name" => name }
        end
        feature.action("#{PREFIX}.remove",
                       :description => "Erase an underlay's Group, and its own tag when it is not the active tag " \
                                       "and nothing else in the Model, placed or not, is on it. One Undo step. " \
                                       "Refuses target.foreign_records when another feature's record is inside " \
                                       "the Group.",
                       :refuses => CHANGED + ["target.foreign_records"], :params => object({ "id" => ID }),
                       :result => object({ "id" => ID }), :undo_name => "Remove Underlay",
                       :side_effects => "Erases the Group and its tag.",
                       :examples => [{ "id" => EXAMPLE_ID }]) do |request, proposal|
          Drawing.check_closed!(request.model)
          found = existing(request.model, request.params.fetch("id"))
          Records::EntityStore.check_subtree_removal!(found.group, found.path, :owned => [Schema::STORE])
          proposal.add_step(RemoveStep.new(:id => found.record.fetch("id"), :before => found.record),
                            :scopes => scopes(found.path))
          { "id" => found.record.fetch("id") }
        end
      end

      def install_split(feature)
        feature.action("#{PREFIX}.split",
                       :description => "Replace an underlay that holds several views, such as a sheet of " \
                                       "elevations, with one underlay a view, each locked and on a tag of its own. A " \
                                       "view takes every Edge with an end inside its box, whole, the rule " \
                                       "#{PREFIX}.edges.list reads box_m by; an Edge with an end in two boxes goes " \
                                       "to both, and one no view takes goes with the sheet. The views keep the " \
                                       "sheet's coordinates, place in the Model, kind, file name and checksum, and " \
                                       "are not placed. One Undo step.",
                       :refuses => CHANGED + %w[underlay.empty underlay.holds_other target.foreign_records],
                       :params => object({ "id" => ID,
                                           "views" => described(VIEWS, "The views to split off, each by its box.") }),
                       :result => object({
                         "views" => list(object({ "id" => ID, "name" => TEXT, "edges" => EDGES_TAKEN })),
                         "edges_left" => described(COUNT, "How many of the sheet's Edges no view took.")
                       }), :undo_name => "Split Underlay",
                       :side_effects => "Erases the sheet's Group, and its own tag when it is not the active tag and " \
                                        "nothing else is on it, and adds a Group and a tag a view.",
                       :examples => [{ "id" => EXAMPLE_ID,
                                       "views" => [{ "name" => "South elevation", "box_m" => [[0, 0], [12, 9]] },
                                                   { "name" => "North elevation",
                                                     "box_m" => [[15, 0], [27, 9]] }] }]) do |request, proposal|
          Drawing.check_closed!(request.model)
          found = existing(request.model, request.params.fetch("id"))
          Views.check_sheet!(found)
          allocate = Records::Identity.allocator(request, request.params)
          views = request.params.fetch("views").map do |view|
            view.merge("id" => allocate.call(Schema::ID_PREFIX), "name" => view.fetch("name").strip)
          end
          cut = Views.cut(found.group, views.map { |view| view.fetch("box_m") })
          refuse_empty_view!(views, cut)
          proposal.add_step(SplitStep.new(:id => found.record.fetch("id"), :before => found.record, :views => views),
                            :scopes => scopes(found.path))
          { "views" => views.zip(cut.taken).map do |view, edges|
            { "id" => view.fetch("id"), "name" => view.fetch("name"), "edges" => edges.length }
          end, "edges_left" => cut.left }
        end
      end

      def refuse_empty_view!(views, cut)
        empty = views.zip(cut.taken).find { |_view, edges| edges.empty? }
        return unless empty

        raise CodedError.new("underlay.empty", "No line of the drawing ends inside the view " \
                                               "#{empty.first.fetch('name')}.")
      end

      def install_lists(feature)
        feature.query("#{PREFIX}.list",
                      :description => "The underlays at the Model root, a bounded page at a time in a fixed order: " \
                                      "each one's name, kind, file name, fit, height or plane, tag and whether it " \
                                      "is shown. Reads no drawing's contents. A cursor is refused after the Model " \
                                      "changes.",
                      :refuses => %w[query.limit_invalid query.cursor_expired],
                      :params => object({ "limit" => Pages::LIMIT, "cursor" => Pages::CURSOR },
                                        :optional => %w[limit cursor]),
                      :result => object({ "underlays" => list(ROW), "total" => Pages::TOTAL,
                                          "next_cursor" => Pages::NEXT_CURSOR }),
                      :examples => [{}, { "limit" => 20 }]) { |request| Inventory.list(request) }
        feature.query("#{PREFIX}.all",
                      :response => { "bounded" => false, "prefer" => "#{PREFIX}.list" },
                      :description => "Every underlay at the Model root in one read, each row as #{PREFIX}.list " \
                                      "returns it, for the panel.",
                      :refuses => [], :params => object({}),
                      :result => object({ "underlays" => list(ROW) }),
                      :examples => [{}]) { |request| Inventory.all(request.session) }
      end

      def install_reads(feature)
        feature.query("#{PREFIX}.edges.list",
                      :description => "One drawing's Edges in its own coordinates, metres, a bounded page at a " \
                                      "time in a fixed order, optionally only those with an end inside box_m. A " \
                                      "cursor is refused after the filter, the drawing or the Model changes.",
                      :refuses => %w[target.not_found target.ambiguous query.limit_invalid query.cursor_expired],
                      :params => object({
                        "id" => ID,
                        "box_m" => described(Schema::PAIR_2D, "Two opposite corners in either order, metres."),
                        "limit" => Pages::LIMIT, "cursor" => Pages::CURSOR
                      }, :optional => %w[box_m limit cursor]),
                      :result => object({ "id" => ID, "edges_m" => list(EDGE), "total" => Pages::TOTAL,
                                          "next_cursor" => Pages::NEXT_CURSOR }),
                      :examples => [{ "id" => EXAMPLE_ID }]) do |request|
          Inventory.edges(request)
        end
        feature.query("#{PREFIX}.selection",
                      :description => "The selected Groups and components at the Model root, each with whether " \
                                      "#{PREFIX}.mark takes it, and the code and message when it does not; the " \
                                      "first #{Markable::SELECTION_LIMIT}. None while a Group is open.",
                      :refuses => [], :params => object({}),
                      :result => object({ "groups" => list(SELECTION_ROW),
                                          "group_total" => { "type" => "integer", "minimum" => 0 } }),
                      :examples => [{}]) { |request| Markable.selection(request.model) }
      end

      def install_view(feature)
        feature.view_command("#{PREFIX}.set_visible",
                             :description => "Show or hide an underlay through its own tag.",
                             :refuses => %w[target.not_found target.ambiguous],
                             :params => object({ "id" => ID, "visible" => VISIBLE }),
                             :result => object({ "id" => ID, "tag_name" => TEXT, "shown" => { "type" => "boolean" } }),
                             :examples => [{ "id" => EXAMPLE_ID, "visible" => false }]) do |request|
          View.set_visible(request.model, request.params.fetch("id"), request.params.fetch("visible"))
        end
        feature.view_command("#{PREFIX}.locate",
                             :description => "Frame an underlay in the view, and select it when no Group is open.",
                             :refuses => %w[target.not_found target.ambiguous], :params => object({ "id" => ID }),
                             :result => object({ "id" => ID, "entity_path" => ROOT_PATH }),
                             :examples => [{ "id" => EXAMPLE_ID }]) do |request|
          View.locate(request.model, request.params.fetch("id"))
        end
      end

      # Every underlay step writes at the Model root. The drawing is never a member, so it is fingerprinted by its
      # name, transformation, mark and count, not Edge by Edge (Operations::EntityScope); MutationScope covers the
      # definitions, tags, tag folders, tag assignments and locks, and names the root Group at `path` the step
      # changes, none for an import.
      def scopes(path)
        [Operations::EntityScope.new([], :members => []), MutationScope.new(:targets => path)]
      end

      def existing(model, id)
        Drawing.find!(model, id)
      end
    end
  end
end
