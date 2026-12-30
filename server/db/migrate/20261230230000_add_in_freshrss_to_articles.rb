class AddInFreshrssToArticles < ActiveRecord::Migration[8.1]
  def change
    # "read" once rsscast has marked it so, or "starred" if it was left alone for that.
    add_column :articles, :in_freshrss, :string
  end
end
