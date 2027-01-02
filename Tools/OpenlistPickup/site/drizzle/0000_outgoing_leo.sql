CREATE TABLE `destination` (
	`slot` integer PRIMARY KEY NOT NULL,
	`owner` text NOT NULL,
	`id` text NOT NULL,
	`sealed` text NOT NULL,
	`deadline` integer NOT NULL,
	`checked` integer NOT NULL
);
