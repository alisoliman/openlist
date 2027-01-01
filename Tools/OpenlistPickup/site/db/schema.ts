import { integer, sqliteTable, text } from "drizzle-orm/sqlite-core";

// One private installation, one verified destination. No task record or history.
export const destination = sqliteTable("destination", {
  slot: integer("slot").primaryKey(),
  owner: text("owner").notNull(),
  id: text("id").notNull(),
  sealed: text("sealed").notNull(),
  deadline: integer("deadline").notNull(),
  checked: integer("checked").notNull(),
});

// Last pairing outcome only. Never persist request bodies, headers, or URLs here.
export const connection = sqliteTable("connection", {
  slot: integer("slot").primaryKey(),
  step: text("step").notNull(),
  updated: integer("updated").notNull(),
});
