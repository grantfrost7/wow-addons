--[[---------------------------------------------------------------------------
    OBSOLETE - this file is no longer loaded and can be deleted.

    It held the SavedVariables workaround for the Forever client, which wrote
    SavedVariables but did not read them back when addons loaded. The
    September 2026 client fixed that: the load counter in ForeverForgeDB now
    increments across reloads, which it could only do if the file is being
    read back.

    Settings now resolve from the schema defaults and SavedVariables alone.
    Nothing references this file, and no .toc lists it.

    Safe to delete.
-------------------------------------------------------------------------------]]
