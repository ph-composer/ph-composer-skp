# frozen_string_literal: true

require "tmpdir"

# Synthetic drawings brought in through the public API, for the underlay tests: a session to call it in, a file
# written to a private folder and chosen as the panel does, and the Groups it makes.
module UnderlayDrawings
  API = PhComposer::API
  STORE = PhComposer::Underlays::Schema::STORE
  PREFIX = "ph_composer.underlays"

  private

  def connect_underlays
    @folder = Dir.mktmpdir("PRIVATE-SOURCE")
    @model = Sketchup.active_model
    @session = PhComposer::Sessions.for(@model)
    @context = API.connect(:session_id => @session.id)
    @sequence = 0
    Sketchup::DefinitionList.reset_imports
  end

  def write(name, text)
    File.join(@folder, name).tap { |path| File.write(path, text) }
  end

  # The native picker answers `path`, as the panel's Import drawing… does.
  def choose(path)
    setup = API.connect(:session_id => @session.id, :capabilities => %w[read setup])
    UI.stub(:openpanel, ->(*) { path }) do
      PhComposer::NativeApproval.setup(setup, "#{PREFIX}.files.choose", {})
    end
  end

  def chosen(path)
    outcome = choose(path)
    assert_equal "completed", outcome.fetch("status"), outcome.inspect
    outcome.dig("value", "file_id")
  end

  def import_drawing(name, text)
    outcome = invoke("#{PREFIX}.import", "file_id" => chosen(write(name, text)))
    assert_equal "completed", outcome.fetch("status"), outcome.inspect
    outcome.dig("value", "id")
  end

  def drawing(id)
    @model.entities.to_a.find { |entity| STORE.marks?(entity) && STORE.read(entity).fetch("id") == id }
  end

  def underlay_group
    groups = @model.entities.to_a.select { |entity| STORE.marks?(entity) }
    assert_equal 1, groups.length
    groups.first
  end

  def edge(from, to)
    Sketchup::Edge.new(Sketchup::Entities.allocate_persistent_id, Geom::Point3d.new(*from, 0),
                       Geom::Point3d.new(*to, 0))
  end

  # A root Group of one Edge, as a script leaves a drawing it drew itself.
  def edge_group(name)
    Sketchup::Group.new(Sketchup::Entities.allocate_persistent_id, Sketchup::Entities.new([edge([0, 0], [100, 0])]),
                        {}, :name => name).tap { |group| @model.entities << group }
  end

  def committed
    @model.operations.select { |operation| operation.last == :committed }.map(&:first)
  end

  def query(name, params = {})
    API.query(:context => @context, :name => name, :params => params)
  end

  def invoke(name, params)
    @sequence += 1
    API.invoke(:context => @context, :name => name, :params => params,
               :request => { "sequence" => @sequence, "expected_revision" => @session.revision })
  end

  # A preview of `planned` does not stand for `asked`: invoking `asked` with its digest refuses proposal.changed.
  def assert_changed_preview(name, planned, asked)
    preview = API.preview(:context => @context, :name => name, :params => planned)
    assert_equal "completed", preview.fetch("status"), preview.inspect
    @sequence += 1
    outcome = API.invoke(:context => @context, :name => name, :params => asked,
                         :request => { "sequence" => @sequence, "expected_revision" => @session.revision,
                                       "proposal_digest" => preview.fetch("proposal_digest") })
    assert_equal "proposal.changed", outcome.fetch("code"), outcome.inspect
  end
end
