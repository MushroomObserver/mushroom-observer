# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[7.2].define(version: 2026_12_30_140000) do
  create_table "api_keys", id: :integer, charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.datetime "created_at", precision: nil
    t.datetime "last_used", precision: nil
    t.integer "num_uses", default: 0
    t.integer "user_id", null: false
    t.string "key", limit: 128, null: false
    t.text "notes"
    t.datetime "verified", precision: nil
  end

  create_table "articles", id: :integer, charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.string "title"
    t.text "body", size: :medium
    t.integer "user_id"
    t.integer "rss_log_id"
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
  end

  create_table "banners", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.text "message"
    t.integer "version"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "collection_numbers", id: :integer, charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.integer "user_id"
    t.string "name"
    t.string "number"
  end

  create_table "comments", id: :integer, charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.datetime "created_at", precision: nil
    t.integer "user_id"
    t.string "summary", limit: 100
    t.text "comment"
    t.string "target_type", limit: 30
    t.integer "target_id"
    t.datetime "updated_at", precision: nil
    t.index ["target_id", "target_type"], name: "target_index"
  end

  create_table "content_purges", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.integer "user_id"
    t.integer "target_user_id"
    t.string "inat_login", limit: 40
    t.integer "state", default: 0, null: false
    t.integer "image_count", default: 0, null: false
    t.integer "deleted_image_count", default: 0, null: false
    t.integer "cleared_notes_count", default: 0, null: false
    t.integer "placeholder_count", default: 0, null: false
    t.text "error"
    t.datetime "notified_at"
    t.datetime "ended_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["inat_login"], name: "index_content_purges_on_inat_login"
    t.index ["target_user_id"], name: "index_content_purges_on_target_user_id"
  end

  create_table "copyright_changes", id: :integer, charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.integer "user_id", null: false
    t.datetime "updated_at", precision: nil, null: false
    t.string "target_type", limit: 30, null: false
    t.integer "target_id", null: false
    t.integer "year"
    t.string "name"
    t.integer "license_id"
  end

  create_table "donations", id: :integer, charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.decimal "amount", precision: 12, scale: 2
    t.string "who", limit: 100
    t.string "email", limit: 100
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.boolean "anonymous", default: false, null: false
    t.boolean "reviewed", default: true, null: false
    t.integer "user_id"
    t.boolean "recurring", default: false
  end

  create_table "excluded_inat_users", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.string "inat_login", limit: 40, null: false
    t.bigint "inat_user_id"
    t.integer "user_id"
    t.text "reason"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["inat_login"], name: "index_excluded_inat_users_on_inat_login", unique: true
    t.index ["inat_user_id"], name: "index_excluded_inat_users_on_inat_user_id"
  end

  create_table "external_links", id: :integer, charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.integer "user_id"
    t.integer "target_id"
    t.integer "external_site_id"
    t.string "target_type", limit: 64
    t.string "external_id", limit: 64
    t.integer "relationship", default: 0, null: false
    t.datetime "last_synced_at"
    t.date "external_created_on"
    t.virtual "import_source", type: :string, as: "(case when (`relationship` = 1) then concat(`external_site_id`,_utf8mb4':',`target_type`,_utf8mb4':',`external_id`) end)", stored: true
    t.virtual "import_target", type: :string, as: "(case when (`relationship` = 1) then concat(`target_type`,_utf8mb4':',`target_id`) end)", stored: true
    t.index ["external_site_id", "relationship", "target_type", "external_id"], name: "index_external_links_on_site_rel_target_extid"
    t.index ["external_site_id", "target_type", "external_id"], name: "index_external_links_on_site_target_extid"
    t.index ["import_source"], name: "index_external_links_on_import_source", unique: true
    t.index ["import_target"], name: "index_external_links_on_import_target", unique: true
    t.index ["target_type", "target_id", "external_site_id", "external_id"], name: "index_external_links_on_target_and_site_and_extid", unique: true
  end

  create_table "external_site_usages", id: :integer, charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.integer "external_site_id", null: false
    t.datetime "bucket_start", null: false
    t.integer "requests", default: 0, null: false
    t.bigint "bytes_in", default: 0, null: false
    t.bigint "bytes_out", default: 0, null: false
    t.datetime "created_at"
    t.datetime "updated_at"
    t.index ["bucket_start"], name: "index_external_site_usages_on_bucket_start"
    t.index ["external_site_id", "bucket_start"], name: "index_usages_on_site_and_bucket", unique: true
  end

  create_table "external_sites", id: :integer, charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.string "name", limit: 100
    t.integer "project_id"
    t.string "base_url", null: false
    t.text "description"
    t.datetime "last_successful_sync_at"
    t.string "url_template"
    t.integer "requests_per_minute_limit"
    t.integer "requests_per_day_limit"
    t.bigint "bytes_in_per_hour_limit"
    t.bigint "bytes_in_per_day_limit"
    t.text "media_hosts"
    t.datetime "last_alert_poll_at"
  end

  create_table "field_slip_claims", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.integer "observation_id", null: false
    t.integer "user_id", null: false
    t.datetime "expires_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["observation_id"], name: "index_field_slip_claims_on_observation_id", unique: true
  end

  create_table "field_slip_extracts", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.integer "image_id", null: false
    t.integer "user_id", null: false
    t.string "provider", null: false
    t.string "model", null: false
    t.string "prompt_version"
    t.json "data"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "status", default: "complete", null: false
    t.datetime "reviewed_at"
    t.integer "reviewed_by_id"
    t.index ["image_id"], name: "index_field_slip_extracts_on_image_id", unique: true
    t.index ["user_id"], name: "index_field_slip_extracts_on_user_id"
  end

  create_table "field_slip_job_trackers", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.integer "start"
    t.integer "count"
    t.string "prefix"
    t.integer "status"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "pages", default: 0, null: false
    t.string "title", limit: 100, default: "", null: false
    t.integer "user_id"
    t.boolean "one_per_page", default: false, null: false
  end

  create_table "field_slip_review_items", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.integer "project_id", null: false
    t.integer "observation_id", null: false
    t.integer "image_id"
    t.string "kind", null: false
    t.string "code", null: false
    t.string "reason", null: false
    t.datetime "settled_at"
    t.integer "settled_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["observation_id", "kind", "code"], name: "index_field_slip_review_items_on_problem", unique: true
    t.index ["project_id", "settled_at"], name: "index_field_slip_review_items_on_project_id_and_settled_at"
  end

  create_table "field_slips", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.integer "project_id"
    t.string "code", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "user_id"
    t.index ["code"], name: "index_field_slips_on_code", unique: true
  end

  create_table "glossary_term_images", charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.integer "image_id"
    t.integer "glossary_term_id"
  end

  create_table "glossary_term_versions", id: :integer, charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.integer "glossary_term_id"
    t.integer "version"
    t.integer "user_id"
    t.datetime "updated_at", precision: nil
    t.string "name", limit: 1024
    t.text "description"
  end

  create_table "glossary_terms", id: :integer, charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.integer "version"
    t.integer "user_id"
    t.string "name", limit: 1024
    t.integer "thumb_image_id"
    t.text "description"
    t.integer "rss_log_id"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.boolean "locked", default: false, null: false
  end

  create_table "herbaria", id: :integer, charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.text "mailing_address"
    t.integer "location_id"
    t.string "email", limit: 80, default: "", null: false
    t.string "name", limit: 1024
    t.text "description"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.string "code", limit: 8
    t.integer "personal_user_id"
    t.index ["code"], name: "index_herbaria_on_code", unique: true
  end

  create_table "herbarium_curators", charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.integer "user_id", default: 0, null: false
    t.integer "herbarium_id", default: 0, null: false
  end

  create_table "herbarium_records", id: :integer, charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.integer "herbarium_id", null: false
    t.text "notes"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.integer "user_id", null: false
    t.string "initial_det", limit: 221, null: false
    t.string "accession_number", limit: 80, null: false
  end

  create_table "image_gap_checkpoints", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.bigint "last_verified_image_id", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "image_votes", id: :integer, charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.integer "value", null: false
    t.boolean "anonymous", default: false, null: false
    t.integer "user_id"
    t.integer "image_id"
    t.index ["image_id"], name: "index_image_votes_on_image_id"
    t.index ["user_id"], name: "index_image_votes_on_user_id"
  end

  create_table "images", id: { type: :integer, unsigned: true }, charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.string "content_type", limit: 100
    t.integer "user_id"
    t.date "when"
    t.text "notes"
    t.string "copyright_holder"
    t.integer "license_id", default: 10, null: false
    t.integer "num_views", default: 0, null: false
    t.datetime "last_view", precision: nil
    t.integer "width"
    t.integer "height"
    t.float "vote_cache", limit: 53
    t.boolean "ok_for_export", default: true, null: false
    t.string "original_name", limit: 120, default: ""
    t.boolean "transferred", default: false, null: false
    t.boolean "gps_stripped", default: false, null: false
    t.boolean "diagnostic", default: true, null: false
    t.bigint "dhash", unsigned: true
    t.index ["dhash"], name: "index_images_on_dhash"
  end

  create_table "inat_imports", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.integer "user_id"
    t.integer "state", default: 0
    t.text "inat_ids"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "token"
    t.string "inat_username"
    t.boolean "import_all"
    t.integer "importables"
    t.integer "imported_count"
    t.text "response_errors"
    t.datetime "ended_at"
    t.integer "total_imported_count"
    t.integer "total_seconds"
    t.float "avg_import_time", limit: 53
    t.datetime "last_obs_start"
    t.boolean "cancel"
    t.boolean "import_others", default: false, null: false
    t.integer "writeback", default: 0, null: false
    t.text "inat_url"
    t.datetime "started_at"
    t.integer "total_importables"
    t.integer "ignored_not_importable_count", default: 0, null: false
    t.integer "ignored_date_missing_count", default: 0, null: false
    t.integer "ignored_already_imported_count", default: 0, null: false
    t.text "date_missing_inat_ids"
    t.text "license_added_inat_ids"
    t.boolean "recheck_all", default: false, null: false
    t.integer "ignored_unlicensed_count", default: 0, null: false
    t.text "original_inat_url"
    t.integer "project_id"
    t.text "constraint_violation_obs_ids"
    t.text "unlicensed_image_events"
    t.boolean "create_skeletons", default: true, null: false
    t.integer "skeleton_imported_count", default: 0, null: false
    t.text "unlicensed_inat_ids"
    t.bigint "walk_cursor", default: 0, null: false
  end

  create_table "inat_obs_extracts", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.bigint "inat_id", null: false
    t.string "inat_login"
    t.date "observed_on"
    t.decimal "lat", precision: 15, scale: 10
    t.decimal "lng", precision: 15, scale: 10
    t.float "public_accuracy", limit: 53
    t.boolean "obscured", default: false, null: false
    t.string "taxon_name"
    t.string "taxon_rank"
    t.string "place_guess", limit: 1024
    t.text "description"
    t.json "photos"
    t.json "ofvs"
    t.datetime "inat_updated_at"
    t.datetime "fetched_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["inat_id"], name: "index_inat_obs_extracts_on_inat_id", unique: true
    t.index ["inat_login"], name: "index_inat_obs_extracts_on_inat_login"
  end

  create_table "inat_photo_hashes", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.bigint "inat_photo_id", null: false
    t.bigint "dhash", null: false, unsigned: true
    t.datetime "fetched_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["dhash"], name: "index_inat_photo_hashes_on_dhash"
    t.index ["inat_photo_id"], name: "index_inat_photo_hashes_on_inat_photo_id", unique: true
  end

  create_table "inat_target_lookups", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.string "target_type", limit: 30, null: false
    t.integer "target_id", null: false
    t.integer "inat_id"
    t.integer "matching_version", null: false
    t.datetime "target_updated_at", null: false
    t.datetime "checked_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["checked_at"], name: "index_inat_target_lookups_on_checked_at"
    t.index ["target_type", "target_id"], name: "index_inat_target_lookups_on_target", unique: true
  end

  create_table "interests", id: :integer, charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.string "target_type", limit: 30
    t.integer "target_id"
    t.integer "user_id"
    t.boolean "state"
    t.datetime "updated_at", precision: nil
  end

  create_table "languages", id: :integer, charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.string "locale", limit: 40
    t.string "name", limit: 100
    t.string "order", limit: 100
    t.boolean "official", null: false
    t.boolean "beta", null: false
  end

  create_table "licenses", id: :integer, charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.string "display_name", limit: 80
    t.string "url", limit: 200
    t.boolean "deprecated", default: false, null: false
    t.datetime "updated_at", precision: nil
    t.datetime "created_at", precision: nil
  end

  create_table "location_description_admins", charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.integer "location_description_id", default: 0, null: false
    t.integer "user_group_id", default: 0, null: false
  end

  create_table "location_description_authors", charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.integer "location_description_id", default: 0, null: false
    t.integer "user_id", default: 0, null: false
  end

  create_table "location_description_editors", charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.integer "location_description_id", default: 0, null: false
    t.integer "user_id", default: 0, null: false
  end

  create_table "location_description_readers", charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.integer "location_description_id", default: 0, null: false
    t.integer "user_group_id", default: 0, null: false
  end

  create_table "location_description_versions", id: :integer, charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.integer "location_description_id"
    t.integer "version"
    t.datetime "updated_at", precision: nil
    t.integer "user_id"
    t.integer "license_id"
    t.integer "merge_source_id"
    t.text "gen_desc"
    t.text "ecology"
    t.text "species"
    t.text "notes"
    t.text "refs"
  end

  create_table "location_description_writers", charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.integer "location_description_id", default: 0, null: false
    t.integer "user_group_id", default: 0, null: false
  end

  create_table "location_descriptions", id: :integer, charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.integer "version"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.integer "user_id"
    t.integer "location_id"
    t.integer "num_views", default: 0
    t.datetime "last_view", precision: nil
    t.integer "source_type"
    t.string "source_name", limit: 100
    t.string "locale", limit: 8
    t.boolean "public"
    t.integer "license_id"
    t.text "gen_desc"
    t.text "ecology"
    t.text "species"
    t.text "notes"
    t.text "refs"
    t.boolean "ok_for_export", default: true, null: false
    t.integer "project_id"
  end

  create_table "location_versions", id: :integer, charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.string "location_id"
    t.integer "version"
    t.datetime "updated_at", precision: nil
    t.integer "user_id"
    t.float "north", limit: 53
    t.float "south", limit: 53
    t.float "west", limit: 53
    t.float "east", limit: 53
    t.float "high", limit: 53
    t.float "low", limit: 53
    t.string "name", limit: 1024
    t.text "notes"
    t.string "scientific_name", limit: 1024
    t.decimal "box_area", precision: 21, scale: 10
    t.decimal "center_lat", precision: 15, scale: 10
    t.decimal "center_lng", precision: 15, scale: 10
  end

  create_table "locations", id: :integer, charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.integer "version"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.integer "user_id"
    t.integer "description_id"
    t.integer "rss_log_id"
    t.integer "num_views", default: 0
    t.datetime "last_view", precision: nil
    t.decimal "north", precision: 15, scale: 10, null: false
    t.decimal "south", precision: 15, scale: 10, null: false
    t.decimal "west", precision: 15, scale: 10, null: false
    t.decimal "east", precision: 15, scale: 10, null: false
    t.float "high", limit: 53
    t.float "low", limit: 53
    t.boolean "ok_for_export", default: true, null: false
    t.text "notes"
    t.string "name", limit: 1024, null: false
    t.string "scientific_name", limit: 1024, null: false
    t.boolean "locked", default: false, null: false
    t.boolean "hidden", default: false, null: false
    t.decimal "box_area", precision: 21, scale: 10
    t.decimal "center_lat", precision: 15, scale: 10
    t.decimal "center_lng", precision: 15, scale: 10
  end

  create_table "name_description_admins", charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.integer "name_description_id", default: 0, null: false
    t.integer "user_group_id", default: 0, null: false
  end

  create_table "name_description_authors", charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.integer "name_description_id", default: 0, null: false
    t.integer "user_id", default: 0, null: false
  end

  create_table "name_description_editors", charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.integer "name_description_id", default: 0, null: false
    t.integer "user_id", default: 0, null: false
  end

  create_table "name_description_readers", charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.integer "name_description_id", default: 0, null: false
    t.integer "user_group_id", default: 0, null: false
  end

  create_table "name_description_versions", id: :integer, charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.integer "name_description_id"
    t.integer "version"
    t.datetime "updated_at", precision: nil
    t.integer "user_id"
    t.integer "license_id"
    t.integer "merge_source_id"
    t.text "gen_desc"
    t.text "diag_desc"
    t.text "distribution"
    t.text "habitat"
    t.text "look_alikes"
    t.text "uses"
    t.text "notes"
    t.text "refs"
  end

  create_table "name_description_writers", charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.integer "name_description_id", default: 0, null: false
    t.integer "user_group_id", default: 0, null: false
  end

  create_table "name_descriptions", id: :integer, charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.integer "version"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.integer "user_id"
    t.integer "name_id"
    t.integer "review_status", default: 1
    t.datetime "last_review", precision: nil
    t.integer "reviewer_id"
    t.boolean "ok_for_export", default: true, null: false
    t.integer "num_views", default: 0
    t.datetime "last_view", precision: nil
    t.integer "source_type"
    t.string "source_name", limit: 100
    t.string "locale", limit: 8
    t.boolean "public"
    t.integer "license_id"
    t.text "gen_desc"
    t.text "diag_desc"
    t.text "distribution"
    t.text "habitat"
    t.text "look_alikes"
    t.text "uses"
    t.text "notes"
    t.text "refs"
    t.integer "project_id"
  end

  create_table "name_trackers", id: :integer, charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.integer "user_id", default: 0, null: false
    t.integer "name_id"
    t.text "note_template"
    t.datetime "updated_at", precision: nil
    t.boolean "require_specimen", default: false, null: false
    t.boolean "approved", default: true, null: false
    t.index ["user_id", "name_id"], name: "index_name_trackers_on_user_id_and_name_id", unique: true
  end

  create_table "name_versions", id: :integer, charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.integer "name_id"
    t.integer "version"
    t.datetime "updated_at", precision: nil
    t.integer "user_id"
    t.string "text_name", limit: 100
    t.string "search_name", limit: 221
    t.string "display_name", limit: 204
    t.string "sort_name", limit: 241
    t.string "author", limit: 100
    t.text "citation"
    t.boolean "deprecated", default: false, null: false
    t.integer "correct_spelling_id"
    t.text "notes"
    t.integer "rank"
    t.string "lifeform", limit: 1024, default: " ", null: false
    t.integer "icn_id"
    t.text "classification"
    t.index ["name_id", "version"], name: "index_name_versions_on_name_id_and_version"
  end

  create_table "names", id: :integer, charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.integer "version"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.integer "user_id"
    t.integer "description_id"
    t.integer "rss_log_id"
    t.integer "num_views", default: 0
    t.datetime "last_view", precision: nil
    t.integer "rank"
    t.string "text_name", limit: 100
    t.string "search_name", limit: 221
    t.string "display_name", limit: 204
    t.string "sort_name", limit: 241
    t.text "citation"
    t.boolean "deprecated", default: false, null: false
    t.integer "synonym_id"
    t.integer "correct_spelling_id"
    t.text "notes"
    t.text "classification"
    t.boolean "ok_for_export", default: true, null: false
    t.string "author", limit: 100
    t.string "lifeform", limit: 1024, default: " ", null: false
    t.boolean "locked", default: false, null: false
    t.integer "icn_id"
    t.index ["correct_spelling_id"], name: "index_names_on_correct_spelling_id"
    t.index ["icn_id"], name: "index_names_on_icn_id"
    t.index ["search_name"], name: "fulltext_names_search_name", type: :fulltext
    t.index ["search_name"], name: "index_names_on_search_name"
    t.index ["synonym_id"], name: "synonym_index"
    t.index ["text_name"], name: "index_names_on_text_name"
  end

  create_table "naming_reasons", id: :integer, charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.integer "naming_id"
    t.integer "reason"
    t.text "notes"
  end

  create_table "namings", id: :integer, charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.integer "observation_id"
    t.integer "name_id"
    t.integer "user_id"
    t.float "vote_cache", limit: 53, default: 0.0
    t.text "reasons"
    t.integer "external_site_id"
    t.index ["external_site_id"], name: "index_namings_on_external_site_id"
    t.index ["name_id"], name: "index_namings_on_name_id"
    t.index ["observation_id", "user_id", "name_id"], name: "index_namings_on_obs_user_name", unique: true
    t.index ["observation_id"], name: "index_namings_on_observation_id"
  end

  create_table "observation_collection_numbers", charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.integer "collection_number_id"
    t.integer "observation_id"
  end

  create_table "observation_herbarium_records", charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.integer "observation_id", default: 0, null: false
    t.integer "herbarium_record_id", default: 0, null: false
  end

  create_table "observation_images", charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.integer "image_id", default: 0, null: false
    t.integer "observation_id", default: 0, null: false
    t.integer "rank", default: 0, null: false
    t.index ["image_id"], name: "index_observation_images_on_image_id"
    t.index ["observation_id"], name: "index_observation_images_on_observation_id"
  end

  create_table "observation_participants", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.integer "observation_id", null: false
    t.bigint "participant_id", null: false
    t.integer "role", null: false
    t.integer "source", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["observation_id", "participant_id", "role"], name: "index_obs_participants_unique", unique: true
    t.index ["participant_id", "role"], name: "index_observation_participants_on_participant_id_and_role"
  end

  create_table "observation_views", charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.integer "observation_id"
    t.integer "user_id"
    t.datetime "last_view", precision: nil
    t.boolean "reviewed"
    t.index ["observation_id"], name: "observation_index"
    t.index ["user_id"], name: "user_index"
  end

  create_table "observations", id: { type: :integer, unsigned: true }, charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.date "when"
    t.integer "user_id"
    t.boolean "specimen", default: false, null: false
    t.text "notes"
    t.integer "thumb_image_id"
    t.integer "name_id"
    t.integer "location_id"
    t.boolean "is_collection_location", default: true, null: false
    t.float "vote_cache", limit: 53, default: 0.0
    t.integer "num_views", default: 0, null: false
    t.datetime "last_view", precision: nil
    t.integer "rss_log_id"
    t.decimal "lat", precision: 15, scale: 10
    t.decimal "lng", precision: 15, scale: 10
    t.string "where", limit: 1024
    t.integer "alt"
    t.string "lifeform", limit: 1024
    t.string "text_name", limit: 100
    t.boolean "gps_hidden", default: false, null: false
    t.integer "source"
    t.datetime "log_updated_at", precision: nil
    t.boolean "needs_naming", default: false, null: false
    t.integer "inat_id"
    t.decimal "location_lat", precision: 15, scale: 10
    t.decimal "location_lng", precision: 15, scale: 10
    t.integer "occurrence_id"
    t.boolean "gps_dubious", default: false, null: false
    t.string "collector", limit: 1024
    t.integer "collector_user_id"
    t.integer "inat_import_id"
    t.datetime "reflected_at"
    t.boolean "placeholder", default: false, null: false
    t.text "skeleton_omissions"
    t.decimal "inat_public_lat", precision: 15, scale: 10
    t.decimal "inat_public_lng", precision: 15, scale: 10
    t.float "inat_public_accuracy", limit: 53
    t.index ["collector_user_id"], name: "index_observations_on_collector_user_id"
    t.index ["created_at", "id"], name: "index_observations_on_created_at_and_id"
    t.index ["inat_import_id"], name: "index_observations_on_inat_import_id"
    t.index ["location_id"], name: "index_observations_on_location_id"
    t.index ["log_updated_at", "id"], name: "index_observations_on_log_updated_at_and_id"
    t.index ["name_id"], name: "index_observations_on_name_id"
    t.index ["needs_naming"], name: "needs_naming_index"
    t.index ["occurrence_id"], name: "index_observations_on_occurrence_id"
    t.index ["reflected_at"], name: "index_observations_on_reflected_at"
    t.index ["user_id", "created_at"], name: "index_observations_on_user_id_and_created_at"
    t.index ["when", "id"], name: "index_observations_on_when_and_id"
    t.index ["where"], name: "fulltext_observations_where", type: :fulltext
  end

  create_table "occurrences", id: :integer, charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.integer "user_id"
    t.integer "primary_observation_id"
    t.boolean "has_specimen", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "field_slip_id"
    t.index ["field_slip_id"], name: "index_occurrences_on_field_slip_id", unique: true
    t.index ["primary_observation_id"], name: "index_occurrences_on_primary_observation_id"
    t.index ["user_id"], name: "index_occurrences_on_user_id"
  end

  create_table "original_image_requests", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.integer "user_id"
    t.integer "image_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "participant_distinctions", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.string "text_a", null: false
    t.string "text_b", null: false
    t.integer "user_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["text_a", "text_b"], name: "index_participant_distinctions_pair", unique: true
  end

  create_table "participant_spellings", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.bigint "participant_id", null: false
    t.string "spelling", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "match_key", default: "", null: false
    t.index ["match_key"], name: "index_participant_spellings_on_match_key"
    t.index ["participant_id"], name: "index_participant_spellings_on_participant_id"
    t.index ["spelling"], name: "index_participant_spellings_on_spelling", unique: true
  end

  create_table "participant_versions", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.string "item_type", null: false
    t.bigint "item_id", null: false
    t.string "event", null: false
    t.string "whodunnit"
    t.text "object", size: :long
    t.text "object_changes", size: :long
    t.bigint "participant_id"
    t.text "note"
    t.text "moved_links", size: :long
    t.datetime "created_at"
    t.index ["item_type", "item_id"], name: "index_participant_versions_on_item_type_and_item_id"
    t.index ["participant_id", "created_at"], name: "index_participant_versions_on_participant_id_and_created_at"
  end

  create_table "participants", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.string "name", null: false
    t.integer "user_id"
    t.string "inat_username"
    t.boolean "hidden", default: false, null: false
    t.bigint "merged_into_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["inat_username"], name: "index_participants_on_inat_username", unique: true
    t.index ["name"], name: "index_participants_on_name"
    t.index ["user_id"], name: "index_participants_on_user_id", unique: true
  end

  create_table "project_alerts", id: :integer, charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.integer "project_id", null: false
    t.integer "external_site_id"
    t.string "remote_identification_id", limit: 100
    t.string "remote_observation_id", limit: 100
    t.string "name"
    t.date "observed_on"
    t.datetime "alerted_at"
    t.datetime "created_at"
    t.datetime "updated_at"
    t.string "kind", limit: 20, default: "new_observation", null: false
    t.string "target_name"
    t.integer "observation_id"
    t.string "target_type", limit: 20
    t.integer "target_id"
    t.boolean "provisional", default: false, null: false
    t.text "edits"
    t.index ["external_site_id"], name: "index_project_alerts_on_external_site_id"
    t.index ["project_id", "external_site_id", "remote_identification_id"], name: "index_project_site_alerts_on_project_site_and_ident", unique: true
    t.index ["project_id", "external_site_id", "remote_observation_id"], name: "index_project_site_alerts_on_project_site_and_obs"
    t.index ["project_id", "observation_id"], name: "index_project_alerts_on_project_and_observation"
    t.index ["project_id", "target_type", "target_id"], name: "index_project_alerts_on_project_and_target", unique: true
  end

  create_table "project_aliases", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.integer "project_id", null: false
    t.integer "target_id", null: false
    t.string "target_type", null: false
    t.string "name"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["name", "project_id"], name: "index_project_aliases_on_name_and_project_id", unique: true
    t.index ["project_id"], name: "index_project_aliases_on_project_id"
    t.index ["target_type", "target_id"], name: "index_project_aliases_on_target_type_and_target_id"
  end

  create_table "project_excluded_observations", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.integer "observation_id", null: false
    t.integer "project_id", null: false
    t.index ["observation_id"], name: "index_project_excluded_observations_on_observation_id"
    t.index ["project_id", "observation_id"], name: "index_project_excluded_observations_on_project_and_obs", unique: true
    t.index ["project_id"], name: "index_project_excluded_observations_on_project_id"
  end

  create_table "project_external_sites", id: :integer, charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.integer "project_id", null: false
    t.integer "external_site_id", null: false
    t.string "remote_project_id", limit: 100
    t.string "remote_project_name"
    t.boolean "importing", default: false, null: false
    t.datetime "created_at"
    t.datetime "updated_at"
    t.integer "candidate_count"
    t.datetime "candidate_count_checked_at"
    t.boolean "auto_import", default: false, null: false
    t.index ["external_site_id"], name: "index_project_external_sites_on_external_site_id"
    t.index ["project_id", "external_site_id"], name: "index_project_sites_on_project_and_site", unique: true
  end

  create_table "project_images", charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.integer "image_id", null: false
    t.integer "project_id", null: false
    t.index ["project_id", "image_id"], name: "index_project_images_unique", unique: true
  end

  create_table "project_members", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.integer "project_id"
    t.integer "user_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "trust_level", default: 1, null: false
  end

  create_table "project_observations", charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.integer "observation_id", null: false
    t.integer "project_id", null: false
    t.boolean "unreviewed", default: false, null: false
    t.index ["observation_id"], name: "index_project_observations_on_observation_id"
    t.index ["project_id", "observation_id"], name: "index_project_observations_unique", unique: true
    t.index ["project_id"], name: "index_project_observations_on_project_id"
  end

  create_table "project_species_lists", charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.integer "project_id", null: false
    t.integer "species_list_id", null: false
  end

  create_table "project_target_locations", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.integer "project_id", null: false
    t.integer "location_id", null: false
    t.index ["location_id"], name: "index_project_target_locations_on_location_id"
    t.index ["project_id", "location_id"], name: "index_project_target_locations_on_project_id_and_location_id", unique: true
    t.index ["project_id"], name: "index_project_target_locations_on_project_id"
  end

  create_table "project_target_names", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.integer "project_id", null: false
    t.integer "name_id", null: false
    t.index ["name_id"], name: "index_project_target_names_on_name_id"
    t.index ["project_id", "name_id"], name: "index_project_target_names_on_project_id_and_name_id", unique: true
    t.index ["project_id"], name: "index_project_target_names_on_project_id"
  end

  create_table "projects", id: :integer, charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.integer "user_id", default: 0, null: false
    t.integer "admin_group_id", default: 0, null: false
    t.integer "user_group_id", default: 0, null: false
    t.string "title", limit: 100, default: "", null: false
    t.text "summary"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.integer "rss_log_id"
    t.boolean "open_membership", default: false, null: false
    t.integer "location_id"
    t.integer "image_id"
    t.date "start_date"
    t.date "end_date"
    t.string "field_slip_prefix"
    t.integer "next_field_slip", default: 0, null: false
    t.text "alert_recipient_ids"
    t.boolean "add_automatically", default: false, null: false
    t.index ["field_slip_prefix"], name: "index_projects_on_field_slip_prefix", unique: true
  end

  create_table "publications", id: :integer, charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.integer "user_id"
    t.text "full"
    t.string "link"
    t.text "how_helped"
    t.boolean "mo_mentioned"
    t.boolean "peer_reviewed"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
  end

  create_table "query_records", id: :integer, charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.datetime "updated_at", precision: nil
    t.integer "access_count"
    t.text "description"
    t.boolean "permalink", default: false
  end

  create_table "rss_logs", id: :integer, charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.integer "observation_id"
    t.integer "species_list_id"
    t.datetime "updated_at", precision: nil
    t.text "notes"
    t.integer "name_id"
    t.integer "location_id"
    t.integer "project_id"
    t.integer "glossary_term_id"
    t.integer "article_id"
    t.datetime "created_at", precision: nil, null: false
    t.index ["observation_id"], name: "index_rss_logs_on_observation_id"
    t.index ["updated_at"], name: "index_rss_logs_on_updated_at"
  end

  create_table "sequences", id: :integer, charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.integer "observation_id"
    t.integer "user_id"
    t.text "locus", size: :medium
    t.text "bases", size: :medium
    t.string "archive"
    t.string "accession"
    t.text "notes", size: :medium
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
  end

  create_table "solid_cable_messages", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.binary "channel", limit: 1024, null: false
    t.binary "payload", size: :long, null: false
    t.datetime "created_at", null: false
    t.bigint "channel_hash", null: false
    t.index ["channel"], name: "index_solid_cable_messages_on_channel"
    t.index ["channel_hash"], name: "index_solid_cable_messages_on_channel_hash"
    t.index ["created_at"], name: "index_solid_cable_messages_on_created_at"
  end

  create_table "solid_queue_batch_executions", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.bigint "batch_id", null: false
    t.datetime "created_at", null: false
    t.index ["batch_id"], name: "index_solid_queue_batch_executions_on_batch_id"
    t.index ["job_id"], name: "index_solid_queue_batch_executions_on_job_id", unique: true
  end

  create_table "solid_queue_batches", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.string "active_job_batch_id"
    t.string "description"
    t.text "on_finish"
    t.text "on_success"
    t.text "on_failure"
    t.text "metadata"
    t.integer "total_jobs", default: 0, null: false
    t.integer "completed_jobs", default: 0, null: false
    t.integer "failed_jobs", default: 0, null: false
    t.datetime "enqueued_at"
    t.datetime "finished_at"
    t.datetime "failed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["active_job_batch_id"], name: "index_solid_queue_batches_on_active_job_batch_id", unique: true
    t.index ["finished_at"], name: "index_solid_queue_batches_on_finished_at"
  end

  create_table "solid_queue_blocked_executions", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.string "queue_name", null: false
    t.integer "priority", default: 0, null: false
    t.string "concurrency_key", null: false
    t.datetime "expires_at", null: false
    t.datetime "created_at", null: false
    t.index ["concurrency_key", "priority", "job_id"], name: "index_solid_queue_blocked_executions_for_release"
    t.index ["expires_at", "concurrency_key"], name: "index_solid_queue_blocked_executions_for_maintenance"
    t.index ["job_id"], name: "index_solid_queue_blocked_executions_on_job_id", unique: true
  end

  create_table "solid_queue_claimed_executions", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.bigint "process_id"
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_claimed_executions_on_job_id", unique: true
    t.index ["process_id", "job_id"], name: "index_solid_queue_claimed_executions_on_process_id_and_job_id"
  end

  create_table "solid_queue_failed_executions", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.text "error"
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_failed_executions_on_job_id", unique: true
  end

  create_table "solid_queue_jobs", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.string "queue_name", null: false
    t.string "class_name", null: false
    t.text "arguments"
    t.integer "priority", default: 0, null: false
    t.string "active_job_id"
    t.datetime "scheduled_at"
    t.datetime "finished_at"
    t.string "concurrency_key"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "batch_id"
    t.index ["active_job_id"], name: "index_solid_queue_jobs_on_active_job_id"
    t.index ["batch_id"], name: "index_solid_queue_jobs_on_batch_id"
    t.index ["class_name"], name: "index_solid_queue_jobs_on_class_name"
    t.index ["finished_at"], name: "index_solid_queue_jobs_on_finished_at"
    t.index ["queue_name", "finished_at"], name: "index_solid_queue_jobs_for_filtering"
    t.index ["scheduled_at", "finished_at"], name: "index_solid_queue_jobs_for_alerting"
  end

  create_table "solid_queue_pauses", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.string "queue_name", null: false
    t.datetime "created_at", null: false
    t.index ["queue_name"], name: "index_solid_queue_pauses_on_queue_name", unique: true
  end

  create_table "solid_queue_processes", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.string "kind", null: false
    t.datetime "last_heartbeat_at", null: false
    t.bigint "supervisor_id"
    t.integer "pid", null: false
    t.string "hostname"
    t.text "metadata"
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.index ["last_heartbeat_at"], name: "index_solid_queue_processes_on_last_heartbeat_at"
    t.index ["name", "supervisor_id"], name: "index_solid_queue_processes_on_name_and_supervisor_id", unique: true
    t.index ["supervisor_id"], name: "index_solid_queue_processes_on_supervisor_id"
  end

  create_table "solid_queue_ready_executions", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.string "queue_name", null: false
    t.integer "priority", default: 0, null: false
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_ready_executions_on_job_id", unique: true
    t.index ["priority", "job_id"], name: "index_solid_queue_poll_all"
    t.index ["queue_name", "priority", "job_id"], name: "index_solid_queue_poll_by_queue"
  end

  create_table "solid_queue_recurring_executions", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.string "task_key", null: false
    t.datetime "run_at", null: false
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_recurring_executions_on_job_id", unique: true
    t.index ["task_key", "run_at"], name: "index_solid_queue_recurring_executions_on_task_key_and_run_at", unique: true
  end

  create_table "solid_queue_recurring_tasks", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.string "key", null: false
    t.string "schedule", null: false
    t.string "command", limit: 2048
    t.string "class_name"
    t.text "arguments"
    t.string "queue_name"
    t.integer "priority", default: 0
    t.boolean "static", default: true, null: false
    t.text "description"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["key"], name: "index_solid_queue_recurring_tasks_on_key", unique: true
    t.index ["static"], name: "index_solid_queue_recurring_tasks_on_static"
  end

  create_table "solid_queue_scheduled_executions", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.string "queue_name", null: false
    t.integer "priority", default: 0, null: false
    t.datetime "scheduled_at", null: false
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_scheduled_executions_on_job_id", unique: true
    t.index ["scheduled_at", "priority", "job_id"], name: "index_solid_queue_dispatch_all"
  end

  create_table "solid_queue_semaphores", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.string "key", null: false
    t.integer "value", default: 1, null: false
    t.datetime "expires_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["expires_at"], name: "index_solid_queue_semaphores_on_expires_at"
    t.index ["key", "value"], name: "index_solid_queue_semaphores_on_key_and_value"
    t.index ["key"], name: "index_solid_queue_semaphores_on_key", unique: true
  end

  create_table "species_list_observations", charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.integer "observation_id", default: 0, null: false
    t.integer "species_list_id", default: 0, null: false
  end

  create_table "species_lists", id: :integer, charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.date "when"
    t.integer "user_id"
    t.string "where", limit: 1024
    t.string "title", limit: 100
    t.text "notes"
    t.integer "rss_log_id"
    t.integer "location_id"
  end

  create_table "synonyms", id: :integer, charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
  end

  create_table "translation_string_versions", id: :integer, charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.integer "version"
    t.integer "translation_string_id"
    t.text "text"
    t.datetime "updated_at", precision: nil
    t.integer "user_id"
    t.integer "language_id"
  end

  create_table "translation_strings", id: :integer, charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.integer "version"
    t.integer "language_id", null: false
    t.string "tag", limit: 100
    t.text "text"
    t.datetime "updated_at", precision: nil
    t.integer "user_id"
    t.index ["language_id", "tag"], name: "index_translation_strings_on_language_id_and_tag"
  end

  create_table "triples", id: :integer, charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.string "subject", limit: 1024
    t.string "predicate", limit: 1024
    t.string "object", limit: 1024
  end

  create_table "user_group_users", charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.integer "user_id", default: 0, null: false
    t.integer "user_group_id", default: 0, null: false
    t.index ["user_group_id", "user_id"], name: "index_user_group_users_unique", unique: true
  end

  create_table "user_groups", id: :integer, charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.string "name", default: "", null: false
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.boolean "meta", default: false
    t.index ["name"], name: "index_user_groups_on_name", unique: true
  end

  create_table "user_stats", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.integer "user_id", default: 0, null: false
    t.integer "comments", default: 0, null: false
    t.integer "images", default: 0, null: false
    t.integer "location_description_authors", default: 0, null: false
    t.integer "location_description_editors", default: 0, null: false
    t.integer "locations", default: 0, null: false
    t.integer "location_versions", default: 0, null: false
    t.integer "name_description_authors", default: 0, null: false
    t.integer "name_description_editors", default: 0, null: false
    t.integer "names", default: 0, null: false
    t.integer "name_versions", default: 0, null: false
    t.integer "namings", default: 0, null: false
    t.integer "observations", default: 0, null: false
    t.integer "sequences", default: 0, null: false
    t.integer "sequenced_observations", default: 0, null: false
    t.integer "species_list_entries", default: 0, null: false
    t.integer "species_lists", default: 0, null: false
    t.integer "translation_strings", default: 0, null: false
    t.integer "votes", default: 0, null: false
    t.string "languages"
    t.string "bonuses"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id"], name: "user_index"
  end

  create_table "users", id: :integer, charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.string "login", limit: 80, default: "", null: false
    t.string "password", limit: 40, default: "", null: false
    t.string "email", limit: 80, default: "", null: false
    t.string "theme", limit: 40
    t.string "name", limit: 80
    t.datetime "created_at", precision: nil
    t.datetime "last_login", precision: nil
    t.datetime "verified", precision: nil
    t.integer "license_id", default: 10, null: false
    t.integer "contribution", default: 0
    t.integer "location_id"
    t.integer "image_id"
    t.string "locale", limit: 5
    t.boolean "email_comments_owner", default: true, null: false
    t.boolean "email_comments_response", default: true, null: false
    t.boolean "email_observations_consensus", default: true, null: false
    t.boolean "email_observations_naming", default: true, null: false
    t.boolean "email_names_author", default: true, null: false
    t.boolean "email_names_editor", default: false, null: false
    t.boolean "email_names_reviewer", default: true, null: false
    t.boolean "email_locations_author", default: true, null: false
    t.boolean "email_locations_editor", default: false, null: false
    t.boolean "email_general_feature", default: true, null: false
    t.boolean "email_general_commercial", default: true, null: false
    t.boolean "email_general_question", default: true, null: false
    t.boolean "email_html", default: true, null: false
    t.datetime "updated_at", precision: nil
    t.boolean "admin"
    t.text "alert"
    t.boolean "email_locations_admin", default: false
    t.boolean "email_names_admin", default: false
    t.integer "thumbnail_size", default: 1
    t.integer "image_size", default: 5
    t.string "default_rss_type", default: "all"
    t.integer "votes_anonymous", default: 1
    t.integer "location_format", default: 1
    t.datetime "last_activity", precision: nil
    t.integer "hide_authors", default: 1, null: false
    t.boolean "thumbnail_maps", default: true, null: false
    t.string "auth_code", limit: 40
    t.integer "keep_filenames", default: 1, null: false
    t.text "notes"
    t.text "mailing_address"
    t.integer "layout_count"
    t.boolean "view_owner_id", default: false, null: false
    t.string "content_filter"
    t.text "notes_template"
    t.boolean "blocked", default: false, null: false
    t.boolean "no_emails", default: false, null: false
    t.string "inat_username"
    t.integer "original_image_quota", default: 0
    t.integer "label_format", default: 1
    t.boolean "inat_import_opt_out", default: false, null: false
    t.boolean "password_reset_required", default: false, null: false
    t.index ["inat_username"], name: "index_users_on_inat_username"
    t.index ["login"], name: "login_index"
    t.index ["name"], name: "index_users_on_name"
  end

  create_table "visual_group_images", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.integer "image_id"
    t.integer "visual_group_id"
    t.boolean "included", default: true, null: false
    t.index ["image_id"], name: "index_visual_group_images_on_image_id"
    t.index ["visual_group_id", "included"], name: "index_visual_group_images_on_visual_group_id_and_included"
  end

  create_table "visual_groups", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.integer "visual_model_id"
    t.string "name", null: false
    t.boolean "approved", default: false, null: false
    t.text "description"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "visual_models", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.string "name", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "votes", id: :integer, charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.integer "naming_id"
    t.integer "user_id"
    t.integer "observation_id", default: 0
    t.boolean "favorite"
    t.float "value", limit: 53
    t.integer "external_site_id"
    t.float "source_value", limit: 53
    t.index ["external_site_id"], name: "index_votes_on_external_site_id"
    t.index ["naming_id"], name: "naming_index"
    t.index ["observation_id"], name: "observation_index"
  end

  add_foreign_key "observations", "users", column: "collector_user_id"
  add_foreign_key "project_aliases", "projects"
  add_foreign_key "solid_queue_batch_executions", "solid_queue_batches", column: "batch_id", on_delete: :cascade
  add_foreign_key "solid_queue_batch_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_blocked_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_claimed_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_failed_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_ready_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_recurring_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_scheduled_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
end
