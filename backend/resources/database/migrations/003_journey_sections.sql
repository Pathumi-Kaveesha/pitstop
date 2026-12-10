-- Copyright (c) 2026 WSO2 LLC. (https://www.wso2.com).
-- WSO2 LLC. licenses this file to you under the Apache License,
-- Version 2.0 (the "License"); you may not use this file except
-- in compliance with the License.
-- You may obtain a copy of the License at
-- http://www.apache.org/licenses/LICENSE-2.0
-- Unless required by applicable law or agreed to in writing,
-- software distributed under the License is distributed on an
-- "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY
-- KIND, either express or implied.  See the License for the
-- specific language governing permissions and limitations
-- under the License.
--
-- 003: written sections inside a journey stage.
--
-- A stage's materials stay in journey_stage_item. This adds the sections Sales Enablement
-- writes by hand: text, cards, tabs, steps, accordion, table, callout and knowledge check.
-- `block` holds the section as JSON; the API checks its shape before saving.
-- Additive only. Rollback: 003_down.sql.

CREATE TABLE `journey_section` (
    `section_id` INT NOT NULL AUTO_INCREMENT,
    `stage_id` INT NOT NULL,
    `section_order` INT NOT NULL DEFAULT 0,
    `title` VARCHAR(100) NOT NULL,
    `block` JSON NOT NULL,
    `created_by` VARCHAR(100) DEFAULT NULL,
    `created_on` TIMESTAMP NULL DEFAULT CURRENT_TIMESTAMP,
    `updated_by` VARCHAR(100) DEFAULT NULL,
    `updated_on` TIMESTAMP NULL DEFAULT NULL ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (`section_id`),
    KEY `idx_section_stage_order` (`stage_id`, `section_order`),
    CONSTRAINT `fk_section_stage` FOREIGN KEY (`stage_id`) REFERENCES `journey_stage` (`stage_id`) ON DELETE CASCADE
);
