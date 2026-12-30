class CreateRsscast < ActiveRecord::Migration[8.1]
  def change
    # A FreshRSS category or feed that rsscast may use, and what is wanted from it.
    create_table :sources do |t|
      t.string :kind, null: false
      t.string :name, null: false
      t.text :brief, null: false
      t.integer :min_words, null: false, default: 600
      t.boolean :enabled, null: false, default: true
      t.timestamps
      t.index [ :kind, :name ], unique: true
    end

    # The interest profile. Each change is a new row, so old selections can be explained.
    create_table :profiles do |t|
      t.text :body, null: false
      t.datetime :created_at, null: false
    end

    create_table :articles do |t|
      t.bigint :freshrss_id, null: false, index: { unique: true }
      t.references :source, null: false, foreign_key: true
      t.string :feed_title, null: false
      t.text :title, null: false
      t.text :author
      t.text :url, index: true
      t.datetime :published_at
      t.text :html, null: false
      t.text :opening, null: false
      t.text :middle, null: false
      t.integer :word_count, null: false
      t.integer :image_count, null: false
      t.string :state, null: false, default: "candidate", index: true
      t.string :state_reason
      t.text :state_detail
      t.integer :failures, null: false, default: 0
      t.timestamps
    end

    create_table :collections do |t|
      t.datetime :finished_at
      t.boolean :succeeded, null: false, default: false
      t.integer :added, :set_aside, :left, null: false, default: 0
      t.text :error
      t.datetime :created_at, null: false, index: true
    end

    create_table :night_runs do |t|
      t.string :status, null: false, default: "running"
      t.string :worker_version
      t.datetime :finished_at
      t.text :error
      t.jsonb :skipped, null: false, default: []
      t.timestamps
    end

    create_table :selections do |t|
      t.references :night_run, null: false, foreign_key: true
      t.references :profile, foreign_key: true
      t.string :prompt_version, null: false
      t.string :model, null: false
      t.jsonb :answers, null: false
      t.datetime :created_at, null: false
    end

    create_table :packages, id: :uuid, default: nil do |t|
      t.references :article, null: false, foreign_key: true
      t.references :night_run, null: false, foreign_key: true
      t.jsonb :manifest, null: false
      t.jsonb :files, null: false
      t.integer :duration_ms, null: false
      t.bigint :bytes, null: false
      t.datetime :created_at, null: false
    end

    # An article with audio. It leaves the queue but the row stays, as history.
    create_table :queue_entries do |t|
      t.references :article, null: false, foreign_key: true, index: { unique: true }
      t.references :package, type: :uuid, foreign_key: true
      t.integer :rank
      t.text :description, null: false
      t.text :reason, null: false
      t.datetime :left_at
      t.string :left_reason
      t.timestamps
    end
  end
end
