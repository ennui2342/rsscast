class CreateListeningEvents < ActiveRecord::Migration[8.1]
  def change
    create_table :listening_events, id: :uuid, default: nil do |t|
      t.references :article, null: false, foreign_key: true
      # Not a foreign key: the history outlasts the package's files.
      t.uuid :package_id, null: false
      t.string :kind, null: false
      t.integer :position_ms, null: false
      t.datetime :happened_at, null: false
      t.datetime :created_at, null: false
    end
  end
end
