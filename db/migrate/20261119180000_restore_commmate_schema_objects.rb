# frozen_string_literal: true

require_relative '20260112140000_create_campaign_delivery_reports'
require_relative '20260112150156_rename_campaign_delivery_report_errors_column'
require_relative '20260112161357_create_campaign_message_mappings'
require_relative '20260115200000_create_inbox_migrations'
require_relative '20260124163545_add_available_for_campaigns_to_labels'
require_relative '20260125000001_add_resend_campaign_support'
require_relative '20260301115653_add_external_job_id_to_campaign_message_mappings'
require_relative '20260302111218_add_reply_tracking_and_sms_support'
require_relative '20260302193618_add_engagement_to_campaign_message_mappings'

class RestoreCommmateSchemaObjects < ActiveRecord::Migration[8.0]
  def up
    # Older CommMate schema dumps omitted these objects but recorded their migrations as applied.
    restore_campaign_reporting
    CreateInboxMigrations.new.migrate(:up) unless table_exists?(:inbox_migrations)
    AddAvailableForCampaignsToLabels.new.migrate(:up) unless column_exists?(:labels, :available_for_campaigns)
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end

  private

  def restore_campaign_reporting
    unless table_exists?(:campaign_delivery_reports)
      CreateCampaignDeliveryReports.new.migrate(:up)
      RenameCampaignDeliveryReportErrorsColumn.new.migrate(:up)
    end
    return if table_exists?(:campaign_message_mappings)

    CreateCampaignMessageMappings.new.migrate(:up)
    AddResendCampaignSupport.new.migrate(:up)
    AddExternalJobIdToCampaignMessageMappings.new.migrate(:up)
    AddReplyTrackingAndSmsSupport.new.migrate(:up)
    AddEngagementToCampaignMessageMappings.new.migrate(:up)
  end
end
