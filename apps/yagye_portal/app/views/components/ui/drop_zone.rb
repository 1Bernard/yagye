# frozen_string_literal: true

module UI
  # Reusable file drop zone. Renders a dashed clickable area with an upload icon,
  # label text, "Drop here or browse" action row, and a hidden file input.
  #
  # The outer element is a <label> whose `for` points to the hidden input, so
  # clicking anywhere in the zone natively opens the file picker — no JS needed.
  # Drag events and Stimulus targets are wired via zone_data / input_data.
  #
  # Sizes:
  #   :sm  — compact, for narrow side panels (e.g. 340px invoice editor)
  #   :md  — standard, for drawers and full-page content areas (default)
  #
  # Usage:
  #   render UI::DropZone.new(
  #     input_name: "csv_file",
  #     accept:     ".csv,text/csv",
  #     label:      "Upload settlement CSV",
  #     hint:       "CSV, XLS · Max 10 MB",
  #     size:       :md,
  #     required:   true,
  #     input_data: { upload_report_target: "file",
  #                   action: "change->upload-report#fileChanged" },
  #     zone_data:  { upload_report_target: "dropZone",
  #                   action: "dragover->upload-report#dragOver drop->upload-report#drop" }
  #   )
  class DropZone < ApplicationComponent
    include UI::Theme

    def initialize(
      input_name:,
      accept:,
      hint:,
      label:      "Drop file here",
      size:       :md,
      required:   false,
      input_data: {},
      zone_data:  {}
    )
      @input_name = input_name
      @accept     = accept
      @hint       = hint
      @label_text = label
      @size       = size
      @required   = required
      @input_data = input_data
      @zone_data  = zone_data
      @input_id   = "dz-#{SecureRandom.hex(4)}"
    end

    def view_template
      label(for: @input_id, class: outer_cls, data: @zone_data) do
        div(class: badge_cls) do
          span(class: icon_cls) { render UI::Icon.new(:upload, class: "w-full h-full") }
        end

        div(class: "flex flex-col items-center #{@size == :sm ? 'gap-[2px]' : 'gap-[3px]'}") do
          p(class: title_cls) { plain @label_text }

          p(class: browse_cls) do
            plain "Drop here or "
            span(class: "font-semibold text-[#3D47F5]") { plain "browse" }
            plain " · #{@hint}" if @size == :sm
          end

          p(class: "text-[12px] text-gray-400") { plain @hint } if @size == :md
        end

        input(
          type:     "file",
          id:       @input_id,
          name:     @input_name,
          accept:   @accept,
          required: @required || nil,
          class:    "sr-only",
          data:     @input_data
        )
      end
    end

    private

    def outer_cls
      padding = @size == :sm ? "py-4 px-3 gap-2" : "py-8 px-6 gap-3"
      "flex flex-col items-center text-center cursor-pointer select-none rounded-xl " \
      "border-2 border-dashed border-gray-200 " \
      "hover:border-[#3D47F5]/40 hover:bg-[#3D47F5]/[0.025] transition-colors #{padding}"
    end

    def badge_cls
      size = @size == :sm ? "w-9 h-9" : "w-10 h-10"
      "#{size} rounded-xl bg-gray-100 flex items-center justify-center flex-shrink-0"
    end

    def icon_cls
      dim = @size == :sm ? "14px" : "17px"
      "flex text-gray-400 w-[#{dim}] h-[#{dim}]"
    end

    def title_cls
      if @size == :sm
        "text-[12.5px] font-semibold text-gray-700 leading-tight"
      else
        "text-[13.5px] font-medium text-gray-800 leading-tight"
      end
    end

    def browse_cls
      @size == :sm ? "text-[11px] text-gray-400" : "text-[12.5px] text-gray-500"
    end
  end
end
