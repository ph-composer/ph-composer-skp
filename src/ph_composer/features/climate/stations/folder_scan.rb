# frozen_string_literal: true

module PhComposer
  module Climate
    module Stations
      # Walks the folder synchronously without caching. SketchUp 2026 read a 1,007-file folder in under 0.1 s.
      # See context/CONTRACTS.md, "The Phius station reader", for file classification and scan bounds.
      module FolderScan
        MAX_ENTRIES = 20_000
        MAX_DEPTH = 16
        # An extension longer than this is cut, before counting, so one odd file name cannot make a long kind.
        MAX_EXTENSION_LENGTH = 16

        # A station as the walk found it. `path` is the file's absolute path and goes no further than this
        # feature's reads; every public row is built from the other fields.
        Station = Struct.new(:key, :stem, :name, :state, :latitude_deg, :longitude_deg, :elevation_m, :path,
                             :keyword_init => true)
        Folder = Struct.new(:path, :relative_segments, :state, :keyword_init => true)
        Listing = Struct.new(:visible_names, :entries_read, :keyword_init => true)
        # What one walk found: the stations in key order, files not read as { extension => count }, and whether
        # the walk read the whole folder.
        # `unreadable` holds the `-mon.txt` files whose header does not read, as Stations with only key, stem, state
        # and path: they are counted in not_read and never listed, but source_status still finds a damaged source.
        Scan = Struct.new(:stations, :unreadable, :not_read, :complete, :keyword_init => true)

        module_function

        # The walk of the folder at `root`, an absolute path to a folder that exists. The bounds are arguments
        # only so a test can reach them with a small folder. A station is listed from its header alone; a file
        # whose header reads and whose series rows do not is listed, and attach refuses it naming the row.
        def call(root, max_entries: MAX_ENTRIES, max_depth: MAX_DEPTH)
          stations = []
          unreadable = []
          not_read = Hash.new(0)
          complete = true
          entries = 0
          pending = [Folder.new(:path => root, :relative_segments => [], :state => File.basename(root))]
          until pending.empty?
            folder = pending.shift
            listing = list(folder.path, max_entries - entries)
            entries += listing.entries_read
            if listing.visible_names.nil?
              complete = false
              # Past the budget nothing more is read anywhere; a folder that cannot be listed stops only itself.
              break if entries >= max_entries

              next
            end

            listing.visible_names.each do |name|
              path = File.join(folder.path, name)
              stat = File.lstat(path)
              if stat.directory? && folder.relative_segments.length < max_depth
                pending << Folder.new(:path => path, :relative_segments => folder.relative_segments + [name],
                                      :state => name)
              elsif stat.directory?
                complete = false
              elsif stat.file?
                key = (folder.relative_segments + [name]).join("/")
                candidate = station(path, stat, key, folder.state)
                if candidate&.name
                  stations << candidate
                else
                  unreadable << candidate if candidate
                  not_read[extension(name)] += 1
                end
              end
            rescue SystemCallError, IOError, EncodingError, ArgumentError
              complete = false
            end
          end
          Scan.new(:stations => stations.sort_by(&:key), :unreadable => unreadable.sort_by(&:key),
                   :not_read => not_read, :complete => complete)
        end

        # A failed listing consumes the entries already read. Hidden names count toward the same budget.
        def list(folder, budget)
          names = []
          count = 0
          Dir.each_child(folder) do |name|
            count += 1
            return Listing.new(:entries_read => budget) if count > budget

            names << name unless name.start_with?(".")
          end
          Listing.new(:visible_names => names.sort, :entries_read => count)
        rescue SystemCallError, IOError
          Listing.new(:entries_read => count)
        end

        # The station a regular file is, nil when it is not a `-mon.txt` file with a name before the suffix, or a
        # Station with no name when its header does not read.
        def station(path, stat, key, state)
          name = File.basename(path)
          stem = name.delete_suffix(PhiusStationFile::SUFFIX)
          return nil if stem == name || stem.empty?

          found = Station.new(:key => key, :stem => stem, :state => state, :path => path)
          return found if stat.size > PhiusStationFile::MAX_BYTES

          # At most one byte past the limit, so a file that grew since its size was read is still refused unread.
          header = PhiusStationFile.header(File.binread(path, PhiusStationFile::MAX_BYTES + 1) || "".b)
          found.name = header.fetch("name")
          found.latitude_deg, found.longitude_deg, found.elevation_m =
            header.values_at("latitude_deg", "longitude_deg", "elevation_m")
          found
        rescue PhiusStationFile::Unreadable, SystemCallError, IOError
          found
        end

        # A file's kind for the counts: its extension in lower case, such as ".xls", or "" for none.
        def extension(name)
          File.extname(name).downcase[0, MAX_EXTENSION_LENGTH]
        end
        private_class_method :list, :station, :extension
      end
    end
  end
end
