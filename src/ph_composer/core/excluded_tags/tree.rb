# frozen_string_literal: true

module PhComposer
  module ExcludedTags
    # Pure-ish tag and folder hierarchy projection over SketchUp's `Model#layers`.
    #
    # Resolves live tags and folders by persistent id, keeps Untagged (`model.layers[0]`) out of
    # both the selectable tree and the excluded set, expands chosen folders to every descendant
    # tag (including nested folders), and resolves stored entries into display rows with missing
    # indicators when a tag or folder was deleted in SketchUp.
    module Tree
      Live = Struct.new(:untagged_id, :tags_by_id, :folders_by_id, :top_folders, :top_tags,
                        :child_folders, :child_tags, :keyword_init => true)

      module_function

      # Indexes the live SketchUp tags and tag folders of `model`. Never touches entity geometry.
      def index(model)
        layers = model.respond_to?(:layers) ? model.layers : nil
        return empty_live unless layers

        untagged = layers[0]
        untagged_id = untagged.respond_to?(:persistent_id) ? untagged.persistent_id : nil
        folders_by_id = {}
        child_folders = Hash.new { |hash, key| hash[key] = [] }
        child_tags = Hash.new { |hash, key| hash[key] = [] }
        top_folders = []
        collect_folders(layers, nil, folders_by_id, child_folders, top_folders)

        tags_by_id = {}
        top_tags = []
        layers.each do |tag|
          next unless valid_entity?(tag)

          tag_id = tag.persistent_id
          next if tag_id == untagged_id

          tags_by_id[tag_id] = tag
          parent = tag.respond_to?(:folder) ? tag.folder : nil
          parent_id = parent && valid_entity?(parent) && parent.respond_to?(:persistent_id) ? parent.persistent_id : nil
          if parent_id && folders_by_id.key?(parent_id)
            child_tags[parent_id] << tag unless child_tags[parent_id].any? { |other| other.persistent_id == tag_id }
          else
            top_tags << tag unless top_tags.any? { |other| other.persistent_id == tag_id }
          end
        end

        Live.new(:untagged_id => untagged_id, :tags_by_id => tags_by_id, :folders_by_id => folders_by_id,
                 :top_folders => top_folders, :top_tags => top_tags,
                 :child_folders => child_folders, :child_tags => child_tags)
      end

      def empty_live
        Live.new(:untagged_id => nil, :tags_by_id => {}, :folders_by_id => {},
                 :top_folders => [], :top_tags => [], :child_folders => {}, :child_tags => {})
      end

      # Persistent ids of every live non-Untagged tag covered by `stored_entries`.
      def excluded_tag_ids(live, stored_entries)
        ids = {}
        Array(stored_entries).each do |entry|
          pid = entry["persistent_id"]
          if entry["kind"] == "tag"
            ids[pid] = true if live.tags_by_id.key?(pid)
          elsif entry["kind"] == "folder" && live.folders_by_id.key?(pid)
            descendant_tags(live, pid).each { |tag| ids[tag.persistent_id] = true }
          end
        end
        ids
      end

      # Every live non-Untagged tag inside folder `folder_id` and its nested subfolders, in tree order.
      def descendant_tags(live, folder_id, seen = {})
        return [] if seen[folder_id]

        seen[folder_id] = true
        result = Array(live.child_tags[folder_id]).dup
        Array(live.child_folders[folder_id]).each do |subfolder|
          result.concat(descendant_tags(live, subfolder.persistent_id, seen))
        end
        result
      end

      # Every ancestor folder persistent id of a live tag or folder (excluding itself).
      def ancestor_folder_ids(live, kind, persistent_id)
        item = kind == "folder" ? live.folders_by_id[persistent_id] : live.tags_by_id[persistent_id]
        return [] unless item

        ancestors = []
        seen = {}
        current = item.respond_to?(:folder) ? item.folder : nil
        while current && valid_entity?(current) && current.respond_to?(:persistent_id)
          pid = current.persistent_id
          break if seen[pid] || !live.folders_by_id.key?(pid)

          seen[pid] = true
          ancestors << pid
          current = current.respond_to?(:folder) ? current.folder : nil
        end
        ancestors
      end

      # Stored entries enriched with current live names, parent folder names, covered tags and missing status.
      def resolve_entries(live, stored_entries)
        Array(stored_entries).map do |entry|
          kind = entry.fetch("kind")
          pid = entry.fetch("persistent_id")
          stored_name = entry.fetch("name")
          if kind == "folder"
            resolve_folder_entry(live, pid, stored_name)
          else
            resolve_tag_entry(live, pid, stored_name)
          end
        end
      end

      # Live tag/folder tree for the Setup picker dialog and agent inspection, excluding Untagged.
      def picker_tree(live, group_counts)
        folders = live.top_folders.map { |folder| folder_node(live, folder, group_counts) }
        tags = live.top_tags.map { |tag| tag_node(tag, group_counts) }
        folders + tags
      end

      # Normalizes candidate entries on write: removes duplicates and drops any live tag or subfolder
      # already covered by a chosen live folder in the same list.
      def normalize_entries(live, entries)
        chosen_folders = entries.select { |entry|
          entry["kind"] == "folder" && live.folders_by_id.key?(entry["persistent_id"])
        }.to_h { |entry| [entry["persistent_id"], true] }
        seen = {}
        entries.each_with_object([]) do |entry, kept|
          key = [entry["kind"], entry["persistent_id"]]
          next if seen[key]

          ancestors = ancestor_folder_ids(live, entry["kind"], entry["persistent_id"])
          next if ancestors.any? { |ancestor_id| chosen_folders.key?(ancestor_id) }

          seen[key] = true
          kept << entry
        end
      end

      def resolve_folder_entry(live, pid, stored_name)
        folder = live.folders_by_id[pid]
        unless folder
          return { "kind" => "folder", "persistent_id" => pid, "stored_name" => stored_name,
                   "name" => stored_name, "missing" => true, "folder_name" => nil, "covered_tags" => [] }
        end

        parent = folder.respond_to?(:folder) ? folder.folder : nil
        parent_name = parent && valid_entity?(parent) ? parent.name.to_s : nil
        { "kind" => "folder", "persistent_id" => pid, "stored_name" => stored_name,
          "name" => folder.name.to_s, "missing" => false, "folder_name" => parent_name,
          "covered_tags" => descendant_tags(live, pid).map { |tag| tag.name.to_s } }
      end

      def resolve_tag_entry(live, pid, stored_name)
        tag = live.tags_by_id[pid]
        unless tag
          return { "kind" => "tag", "persistent_id" => pid, "stored_name" => stored_name,
                   "name" => stored_name, "missing" => true, "folder_name" => nil, "covered_tags" => [] }
        end

        parent = tag.respond_to?(:folder) ? tag.folder : nil
        parent_name = parent && valid_entity?(parent) ? parent.name.to_s : nil
        { "kind" => "tag", "persistent_id" => pid, "stored_name" => stored_name,
          "name" => tag.name.to_s, "missing" => false, "folder_name" => parent_name, "covered_tags" => [] }
      end

      def folder_node(live, folder, group_counts, seen = {})
        pid = folder.persistent_id
        return nil if seen[pid]

        seen[pid] = true
        subfolders = Array(live.child_folders[pid]).filter_map { |sub| folder_node(live, sub, group_counts, seen) }
        tags = Array(live.child_tags[pid]).map { |tag| tag_node(tag, group_counts) }
        total = subfolders.sum { |sub| sub.fetch("group_count") } + tags.sum { |tag| tag.fetch("group_count") }
        { "kind" => "folder", "persistent_id" => pid, "name" => folder.name.to_s,
          "group_count" => total, "folders" => subfolders, "tags" => tags }
      end

      def tag_node(tag, group_counts)
        pid = tag.persistent_id
        { "kind" => "tag", "persistent_id" => pid, "name" => tag.name.to_s,
          "group_count" => group_counts.fetch(pid, 0) }
      end

      def collect_folders(holder, parent_id, folders_by_id, child_folders, top_folders)
        return unless holder.respond_to?(:folders)

        Array(holder.folders).each do |folder|
          next unless valid_entity?(folder) && folder.respond_to?(:persistent_id)

          pid = folder.persistent_id
          next if folders_by_id.key?(pid)

          folders_by_id[pid] = folder
          if parent_id
            child_folders[parent_id] << folder
          else
            top_folders << folder
          end
          collect_folders(folder, pid, folders_by_id, child_folders, top_folders)
        end
      end

      def valid_entity?(entity)
        !entity.respond_to?(:valid?) || entity.valid?
      end

      private_class_method :empty_live, :resolve_folder_entry, :resolve_tag_entry, :folder_node, :tag_node,
                           :collect_folders, :valid_entity?
    end
  end
end
