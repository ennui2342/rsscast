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

ActiveRecord::Schema[8.1].define(version: 2026_12_30_230000) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "articles", force: :cascade do |t|
    t.bigint "freshrss_id", null: false
    t.bigint "source_id", null: false
    t.string "feed_title", null: false
    t.text "title", null: false
    t.text "author"
    t.text "url"
    t.datetime "published_at"
    t.text "html", null: false
    t.text "opening", null: false
    t.text "middle", null: false
    t.integer "word_count", null: false
    t.integer "image_count", null: false
    t.string "state", default: "candidate", null: false
    t.string "state_reason"
    t.text "state_detail"
    t.integer "failures", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "in_freshrss"
    t.index ["freshrss_id"], name: "index_articles_on_freshrss_id", unique: true
    t.index ["source_id"], name: "index_articles_on_source_id"
    t.index ["state"], name: "index_articles_on_state"
    t.index ["url"], name: "index_articles_on_url"
  end

  create_table "collections", force: :cascade do |t|
    t.datetime "finished_at"
    t.boolean "succeeded", default: false, null: false
    t.integer "added", default: 0, null: false
    t.integer "set_aside", default: 0, null: false
    t.integer "left", default: 0, null: false
    t.text "error"
    t.datetime "created_at", null: false
    t.index ["created_at"], name: "index_collections_on_created_at"
  end

  create_table "listening_events", id: :uuid, default: nil, force: :cascade do |t|
    t.bigint "article_id", null: false
    t.uuid "package_id", null: false
    t.string "kind", null: false
    t.integer "position_ms", null: false
    t.datetime "happened_at", null: false
    t.datetime "created_at", null: false
    t.index ["article_id"], name: "index_listening_events_on_article_id"
  end

  create_table "night_runs", force: :cascade do |t|
    t.string "status", default: "running", null: false
    t.string "worker_version"
    t.datetime "finished_at"
    t.text "error"
    t.jsonb "skipped", default: [], null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "packages", id: :uuid, default: nil, force: :cascade do |t|
    t.bigint "article_id", null: false
    t.bigint "night_run_id", null: false
    t.jsonb "manifest", null: false
    t.jsonb "files", null: false
    t.integer "duration_ms", null: false
    t.bigint "bytes", null: false
    t.datetime "created_at", null: false
    t.index ["article_id"], name: "index_packages_on_article_id"
    t.index ["night_run_id"], name: "index_packages_on_night_run_id"
  end

  create_table "profiles", force: :cascade do |t|
    t.text "body", null: false
    t.datetime "created_at", null: false
  end

  create_table "queue_entries", force: :cascade do |t|
    t.bigint "article_id", null: false
    t.uuid "package_id"
    t.integer "rank"
    t.text "description", null: false
    t.text "reason", null: false
    t.datetime "left_at"
    t.string "left_reason"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["article_id"], name: "index_queue_entries_on_article_id", unique: true
    t.index ["package_id"], name: "index_queue_entries_on_package_id"
  end

  create_table "selections", force: :cascade do |t|
    t.bigint "night_run_id", null: false
    t.bigint "profile_id"
    t.string "prompt_version", null: false
    t.string "model", null: false
    t.jsonb "answers", null: false
    t.datetime "created_at", null: false
    t.index ["night_run_id"], name: "index_selections_on_night_run_id"
    t.index ["profile_id"], name: "index_selections_on_profile_id"
  end

  create_table "sources", force: :cascade do |t|
    t.string "kind", null: false
    t.string "name", null: false
    t.text "brief", null: false
    t.integer "min_words", default: 600, null: false
    t.boolean "enabled", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["kind", "name"], name: "index_sources_on_kind_and_name", unique: true
  end

  add_foreign_key "articles", "sources"
  add_foreign_key "listening_events", "articles"
  add_foreign_key "packages", "articles"
  add_foreign_key "packages", "night_runs"
  add_foreign_key "queue_entries", "articles"
  add_foreign_key "queue_entries", "packages"
  add_foreign_key "selections", "night_runs"
  add_foreign_key "selections", "profiles"
end
